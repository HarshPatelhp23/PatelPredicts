# The live SPL player auction: who is on the block and who went unsold. Sales are ordinary
# AuctionRoom records, so anything added from /admin shows up here as well.
module Spl
  class AuctionFloor < ApplicationRecord
    self.table_name = 'spl_auction_floors'

    class Refused < StandardError; end

    BUYS = 6                # players each captain buys
    RESERVE = 2_000_000     # held back for every spot still to fill
    UNITS = { 'lakhs' => 100_000, 'crores' => 10_000_000 }.freeze

    def self.instance = first || create!

    # tells every open auction table to refresh itself
    def self.ping(extra = {})
      ActionCable.server.broadcast('auction_room_channel', { floor: true }.merge(extra))
    rescue StandardError => e
      Rails.logger.warn("SPL auction broadcast failed: #{e.message}")
    end

    def self.money(amount)
      amount = amount.to_i
      return "₹#{(amount / 10_000_000.0).round(2).to_s.delete_suffix('.0')} Cr" if amount.abs >= 10_000_000

      "₹#{(amount / 100_000.0).round(2).to_s.delete_suffix('.0')} L"
    end

    def passed = passed_ids.map(&:to_i)
    def current = current_player_id && AuctionPlayer.auctionable.unsold.find_by(id: current_player_id)
    def remaining = AuctionPlayer.auctionable.unsold.where.not(id: passed).order(:name)

    def spin!
      with_lock do
        raise Refused, "#{current.name} is still on the block. Sell or pass first." if current

        player = remaining.to_a.sample or raise Refused, 'No players left on the wheel.'
        update!(current_player_id: player.id)
      end
      self.class.ping(spin: true)
    end

    def pick!(id)
      with_lock do
        raise Refused, "#{current.name} is still on the block. Sell or pass first." if current && current.id != id.to_i

        player = AuctionPlayer.auctionable.unsold.find_by(id: id) or raise Refused, 'That player is already sold, or is a captain.'
        update!(current_player_id: player.id, passed_ids: passed - [player.id])
      end
      self.class.ping
    end

    # put the player back on the wheel without a sale
    def cancel!
      update!(current_player_id: nil)
      self.class.ping
    end

    def pass!
      with_lock do
        player = current or raise Refused, 'No player is on the block.'
        update!(current_player_id: nil, passed_ids: passed | [player.id])
      end
      self.class.ping
    end

    def requeue!(id)
      update!(passed_ids: id.to_s == 'all' ? [] : passed - [id.to_i])
      self.class.ping
    end

    def self.buys(captain) = captain.auction_players.count - captain.captain_player

    # highest bid that still leaves enough to fill the other spots
    def self.max_bid(captain)
      open = BUYS - buys(captain)
      return 0 if open <= 0

      [captain.remaining_purse.to_i - (open - 1) * RESERVE, 0].max
    end

    def sell!(team_id, amount, unit, override: false)
      with_lock do
        player = current or raise Refused, 'No player is on the block.'
        captain = ::User.captains.find_by(id: team_id) or raise Refused, 'Choose the winning team.'
        factor = UNITS[unit.to_s] or raise Refused, 'Choose lakhs or crores.'
        value = amount.to_f
        price = (value * factor).round
        raise Refused, 'Enter the winning price.' unless price.positive?
        raise Refused, "#{captain.username} has only #{self.class.money(captain.remaining_purse)} left." if price > captain.remaining_purse.to_i

        max = self.class.max_bid(captain)
        if !override && price > max
          raise Refused, max.zero? ? "#{captain.username} already has #{BUYS} players." : "#{captain.username} can bid #{self.class.money(max)} at most, to fill the other spots."
        end

        AuctionRoom.create!(auction_player: player, user: captain, amount: value, amount_unit: unit.to_s)
        update!(current_player_id: nil)
      end
    end

    def undo!
      sale = AuctionRoom.order(:id).last or raise Refused, 'There is no sale to undo.'
      transaction do
        captain = sale.user
        captain.update_columns(remaining_purse: captain.remaining_purse.to_i + sale.current_integer_amount.to_i)
        sale.auction_player.update_columns(sold: false) unless AuctionRoom.where(auction_player_id: sale.auction_player_id).where.not(id: sale.id).exists?
        sale.destroy!
      end
    end

    def state
      sales = AuctionRoom.includes(:auction_player, :user).order(:id).to_a
      sold = AuctionPlayer.auctionable.sold.count
      total = AuctionPlayer.auctionable.count
      passed_players = AuctionPlayer.auctionable.unsold.where(id: passed).order(:name).to_a
      captain_records = AuctionPlayer.all.to_a
      {
        current: current && card(current),
        players: remaining.map { |p| card(p) },
        passed: passed_players.map { |p| { id: p.id, name: p.name } },
        counts: { total: total, sold: sold, unsold: passed_players.size, completed: sold + passed_players.size,
                  remaining: total - sold - passed_players.size },
        teams: ::User.captains.order(:id).map do |c|
          squad = sales.select { |s| s.user_id == c.id }
          own = Spl::Team.captain_record(c, captain_records)
          others = squad.reject { |s| Spl::Team.same_person?(s.player_name, c.username) }
          { id: c.id, name: c.username, team: Spl::Team.name(c), logo: Spl::Team.logo_url(c),
            captain: { name: c.username, batting: own&.batting.to_i, bowling: own&.bowling.to_i },
            squad: others.map { |s| { name: s.player_name, price: self.class.money(s.current_integer_amount),
                                      batting: s.auction_player&.batting.to_i, bowling: s.auction_player&.bowling.to_i } },
            purse: c.remaining_purse.to_i, purse_text: self.class.money(c.remaining_purse),
            buys: self.class.buys(c), max: self.class.max_bid(c), max_text: self.class.money(self.class.max_bid(c)),
            players: squad.size }
        end,
        last_sale: sales.last && { key: sales.last.id, player: sales.last.player_name, team_id: sales.last.user_id,
                                   team: sales.last.user&.username, price: self.class.money(sales.last.current_integer_amount) }
      }
    end

    private

    def card(player)
      { id: player.id, name: player.name, category: player.category.to_s.humanize, batting: player.batting.to_i,
        bowling: player.bowling.to_i, base: player.base_price.to_i, base_text: self.class.money(player.base_price) }
    end
  end
end
