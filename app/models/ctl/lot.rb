module Ctl
  class Lot < ApplicationRecord
    belongs_to :player, class_name: 'Ctl::Player'
    belongs_to :owner, class_name: 'Ctl::User', foreign_key: :ctl_user_id, optional: true
    belongs_to :pool, class_name: 'Ctl::Pool'

    before_validation { self.pool_id ||= owner&.pool_id }
    validate :owner_in_pool, if: -> { owner && (new_record? || will_save_change_to_ctl_user_id?) }

    class Error < StandardError; end

    def self.spin!(pool)
      raise Error, 'Finish the current player first' if pool.lots.where(status: 'live').exists?

      player = available(pool).order(Arel.sql('RANDOM()')).first
      raise Error, 'No players left' unless player

      pool.lots.find_or_initialize_by(player: player).update!(status: 'live')
      ids, names = wheel(pool).transpose
      { names: names, index: ids.index(player.id) }
    end

    # Everyone still in this pool's auction, as [id, name]. Mixed up, but always in the same order,
    # so the wheel on screen does not reshuffle itself between updates.
    def self.wheel(pool) = available(pool).pluck(:id, :name).sort_by { Digest::MD5.hexdigest(_1.first.to_s) }

    # the auctioneer searched for a player and puts them up without spinning
    def self.pick!(pool, player_id)
      raise Error, 'Finish the current player first' if pool.lots.where(status: 'live').exists?

      player = Ctl::Player.find(player_id)
      lot = pool.lots.find_or_initialize_by(player: player)
      raise Error, "#{player.name} is already in #{lot.owner.team_name}" if lot.status == 'sold'

      lot.update!(status: 'live')
      lot
    end

    def self.available(pool) = Ctl::Player.where.not(id: pool.lots.where(status: %w[sold unsold]).select(:player_id))

    # rtm: the buyer is the team that used its card, and the price is the final amount the auctioneer
    # typed, with the extra 50 lakh already in it
    def sell!(buyer, price, rtm)
      transaction do
        lock!
        raise Error, 'This lot is already closed' unless status == 'live'
        raise Error, 'Enter a price' unless price.positive?
        raise Error, "#{buyer.team_name} is not in this pool" unless buyer.pool_id == pool_id

        if rtm
          holder = Ctl::Rtm.holder(player, pool.owners.to_a)
          raise Error, "#{buyer.team_name} cannot use RTM on this player: it does not own the player's franchise" unless holder == buyer

          holder.lock!
          kind = Ctl::Rtm.kind(player)
          used = Ctl::Lot.where(ctl_user_id: holder.id, status: 'sold', rtm: true).includes(:player).to_a
          raise Error, "#{holder.team_name} has already used the #{Ctl::Rtm::NAMES[kind]} RTM" unless Ctl::Rtm.left(holder, used)[kind]
        end
        buyer.lock!
        Ctl::Squad.check!(buyer, player, price)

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

    private

    def owner_in_pool
      errors.add(:base, "#{owner.team_name} is not in this pool") unless owner.pool_id == pool_id
    end
  end
end
