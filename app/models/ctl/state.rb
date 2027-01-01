module Ctl
  module State
    def self.call(pool)
      at = (Time.now.to_f * 1000).to_i
      lots = pool.lots.includes(:owner, :player).order(:updated_at).to_a
      sold = lots.select { _1.status == 'sold' }
      live = lots.find { _1.status == 'live' }
      owners = pool.owners.with_attached_photo.to_a
      {
        at: at,
        pool_id: pool.id,
        pool: Ctl::Lot.wheel(pool).map(&:last),
        live: live && player(live.player),
        match_card: live && match_card(live.player, owners, sold),
        auctioneer: Ctl::Auctioneer.card(Ctl::Auctioneer.current_code(pool)),
        auctioneers: Ctl::Auctioneer::ALL.keys.map { Ctl::Auctioneer.card(_1) },
        owners: owners.map { owner(_1, sold, live&.player) },
        franchises: Ctl::FRANCHISES.map do |code, name|
          { code: code, name: name, logo: logo(code), owner: owners.find { _1.franchise == code }&.team_name }
        end,
        tenth_price: average(owners),
        sold: sold.reverse.map do
          { name: _1.player.name, photo: face(_1.player.name), team: _1.owner.team_name, price: _1.price, rtm: _1.rtm }
        end,
        unsold: lots.count { _1.status == 'unsold' },
        unsold_players: lots.select { _1.status == 'unsold' }.map { { id: _1.player_id, name: _1.player.name } }.sort_by { _1[:name] },
        total: Ctl::Player.count,
        remaining: Ctl::Player.count - lots.count { _1.status != 'live' }
      }
    end

    # Rule 02: once nine are sold, the last franchise is priced at their average
    def self.average(owners)
      done = owners.select(&:franchise)
      (done.sum(&:franchise_price) / 9.0).round if done.size == 9
    end

    def self.owner(user, sold, live = nil)
      squad = sold.select { _1.ctl_user_id == user.id }
                  .sort_by { [Ctl::ROLE_ORDER.index(_1.player.role) || 9, _1.player.name] }
      rtm = Ctl::Rtm.left(user, squad.select(&:rtm))
      left = Ctl::PURSE - user.franchise_price - squad.sum(&:price)
      overseas = squad.count { _1.player.foreigner }
      max, block = Ctl::Squad.max_bid(size: squad.size, left: left, overseas: overseas, foreign: live&.foreigner)
      {
        max_bid: max, block: block, need: Ctl::Squad.needed(squad.size),
        tune: Ctl::Tune.of(user.id),
        id: user.id, team: user.team_name, name: user.name, franchise: user.franchise,
        photo: user.photo.attached? ? Rails.application.routes.url_helpers.rails_blob_path(user.photo, only_path: true) : nil,
        logo: user.franchise && logo(user.franchise), franchise_price: user.franchise_price,
        left: left, rtm: rtm.values.count(true), rtm_bowler: rtm[:bowler], rtm_other: rtm[:other],
        overseas: overseas,
        squad: squad.map do
          { name: _1.player.name, price: _1.price, role: _1.player.role, overseas: _1.player.foreigner, photo: face(_1.player.name) }
        end
      }
    end

    # who may use RTM on the player being auctioned, and whether that card is still unused
    def self.match_card(player, owners, sold)
      holder = Ctl::Rtm.holder(player, owners) or return
      kind = Ctl::Rtm.kind(player)
      used = sold.select { _1.ctl_user_id == holder.id && _1.rtm }
      { id: holder.id, team: holder.team_name, kind: Ctl::Rtm::NAMES[kind], ok: Ctl::Rtm.left(holder, used)[kind] }
    end

    def self.player(p)
      { name: p.name, team: p.team_name, role: p.role.humanize, overseas: p.foreigner, stats: p.stats, photo: face(p.name) }
    end

    def self.face(name)
      file = Ctl::PlayerImage.find(name)
      file ? asset(file) : asset("ipl/#{name.parameterize(separator: '_')}.jpg")
    end

    def self.logo(code) = asset("#{code}.png", "#{code.downcase}.png", "#{code}.jpeg", "#{code.downcase}.jpeg")

    def self.asset(*names)
      found = names.find { Rails.root.join('app/assets/images', _1).file? }
      found && ActionController::Base.helpers.asset_path(found)
    end

    def self.stream(pool) = "ctl_room_#{pool.id}"

    def self.broadcast(pool, event = nil)
      ActionCable.server.broadcast(stream(pool), call(pool).merge(event: event))
    end

    # for changes that every pool sees, such as an edited player
    def self.broadcast_all = Ctl::Pool.order(:id).each { broadcast(_1) }
  end
end
