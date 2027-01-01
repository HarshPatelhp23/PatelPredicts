module Ctl
  class Lot < ApplicationRecord
    belongs_to :player, class_name: 'Ctl::Player'
    belongs_to :owner, class_name: 'Ctl::User', foreign_key: :ctl_user_id, optional: true

    class Error < StandardError; end

    def self.spin!
      raise Error, 'Finish the current player first' if exists?(status: 'live')

      player = Ctl::Player.where.not(id: where(status: %w[sold unsold]).select(:player_id)).order(Arel.sql('RANDOM()')).first
      raise Error, 'No players left' unless player

      find_or_initialize_by(player: player).update!(status: 'live')
      names = Ctl::Player.where.not(id: player.id).order(Arel.sql('RANDOM()')).limit(11).pluck(:name)
      index = rand(names.size + 1)
      names.insert(index, player.name)
      { names: names, faces: names.map { Ctl::State.face(_1) }, index: index }
    end

    # rtm: price is the winning bid; the franchise owner takes the player for 50 lakh more
    def sell!(buyer, price, rtm)
      transaction do
        lock!
        raise Error, 'This lot is already closed' unless status == 'live'
        raise Error, 'Enter a price above zero' unless price.positive?

        if rtm
          team = player.team_name.to_s.strip
          code = Ctl::FRANCHISES.find { |k, v| [k, v].any? { |n| n.casecmp?(team) } }&.first
          holder = code && Ctl::User.find_by(franchise: code)
          raise Error, 'No other owner can use RTM on this player' unless holder && holder != buyer
          raise Error, "#{holder.team_name} has used both RTMs" if holder.rtm_used >= 2

          buyer = holder
          price += 50
        end
        buyer.lock!
        squad = buyer.lots.where(status: 'sold').includes(:player).to_a
        raise Error, 'Not enough purse left' if price > buyer.remaining
        raise Error, 'Squad already has 25 players' if squad.size >= 25
        raise Error, 'Squad already has 8 overseas players' if player.foreigner && squad.count { _1.player.foreigner } >= 8

        buyer.increment!(:rtm_used) if rtm
        update!(status: 'sold', owner: buyer, price: price, rtm: rtm)
      end
    end

    def undo!
      transaction do
        owner&.decrement!(:rtm_used) if rtm
        destroy!
      end
    end
  end
end
