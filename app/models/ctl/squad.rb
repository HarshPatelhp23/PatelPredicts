module Ctl
  # Squad limits during the auction. All money is in lakh.
  module Squad
    def self.needed(size) = [Ctl::SQUAD_MIN - size, 0].max

    # money that must stay in the purse so the team can still reach the minimum squad
    def self.reserve(size) = needed(size) * Ctl::BASE_PRICE

    # [highest price the team may pay now, nil] or [0, reason it cannot bid]
    def self.max_bid(size:, left:, overseas:, foreign: false)
      return [0, 'Squad full'] if size >= Ctl::SQUAD_MAX
      return [0, 'Overseas full'] if foreign && overseas >= Ctl::OVERSEAS_MAX

      max = left - reserve(size + 1) # this purchase fills one of the places
      max < Ctl::BASE_PRICE ? [0, 'Purse too low'] : [max, nil]
    end

    def self.crore(lakh) = format('₹%.2f Cr', lakh / 100.0)

    # raises Ctl::Lot::Error when the team may not buy this player at this price
    # except: a lot being edited, so it is not counted against itself
    def self.check!(team, player, price, except: nil)
      squad = team.lots.where(status: 'sold').where.not(id: except&.id).includes(:player).map(&:player)
      left = team.remaining + (except && except.ctl_user_id == team.id ? except.price.to_i : 0)
      max, reason = max_bid(size: squad.size, left: left, overseas: squad.count(&:foreigner), foreign: player.foreigner)
      raise Ctl::Lot::Error, "#{team.team_name} cannot buy this player: #{reason.downcase}" if reason
      raise Ctl::Lot::Error, "The lowest price is #{crore(Ctl::BASE_PRICE)}" if price < Ctl::BASE_PRICE
      return if price <= max

      more = needed(squad.size + 1)
      raise Ctl::Lot::Error, "#{team.team_name} can pay at most #{crore(max)}: #{crore(reserve(squad.size + 1))} is kept for #{more} more players to reach #{Ctl::SQUAD_MIN}"
    end

    # highest franchise price that still leaves enough for the minimum squad
    def self.franchise_room(team)
      team.remaining + team.franchise_price - reserve(team.lots.where(status: 'sold').count)
    end
  end
end
