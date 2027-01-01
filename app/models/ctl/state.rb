module Ctl
  module State
    def self.call
      at = (Time.now.to_f * 1000).to_i
      lots = Ctl::Lot.includes(:owner, :player).order(:updated_at).to_a
      sold = lots.select { _1.status == 'sold' }
      live = lots.find { _1.status == 'live' }
      pool = Ctl::Player.where.not(id: sold.map(&:player_id)).order(Arel.sql('RANDOM()')).limit(12).pluck(:name)
      {
        at: at,
        faces: pool.map { face(_1) },
        pool: pool,
        live: live && player(live.player),
        owners: (owners = Ctl::User.owners.with_attached_photo.to_a).map { owner(_1, sold) },
        franchises: Ctl::FRANCHISES.map do |code, name|
          { code: code, name: name, logo: logo(code), owner: owners.find { _1.franchise == code }&.team_name }
        end,
        tenth_price: average(owners),
        sold: sold.reverse.map do
          { name: _1.player.name, photo: face(_1.player.name), team: _1.owner.team_name, price: _1.price, rtm: _1.rtm }
        end,
        unsold: lots.count { _1.status == 'unsold' },
        remaining: Ctl::Player.count - lots.count { _1.status != 'live' }
      }
    end

    # Rule 02: once nine are sold, the last franchise is priced at their average
    def self.average(owners)
      done = owners.select(&:franchise)
      (done.sum(&:franchise_price) / 9.0).round if done.size == 9
    end

    def self.owner(user, sold)
      squad = sold.select { _1.ctl_user_id == user.id }
      {
        id: user.id, team: user.team_name, name: user.name, franchise: user.franchise,
        photo: user.photo.attached? ? Rails.application.routes.url_helpers.rails_blob_path(user.photo, only_path: true) : nil,
        logo: user.franchise && logo(user.franchise), franchise_price: user.franchise_price,
        left: Ctl::PURSE - user.franchise_price - squad.sum(&:price), rtm: 2 - user.rtm_used,
        overseas: squad.count { _1.player.foreigner },
        squad: squad.map do
          { name: _1.player.name, price: _1.price, role: _1.player.role, overseas: _1.player.foreigner, photo: face(_1.player.name) }
        end
      }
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

    def self.broadcast(event = nil)
      ActionCable.server.broadcast('ctl_room', call.merge(event: event))
    end
  end
end
