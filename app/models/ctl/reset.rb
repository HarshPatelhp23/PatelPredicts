module Ctl
  # Back to before the auction. Keeps logins, teams, pools, players, schedule, rules and scorecards.
  module Reset
    def self.auction!(pools)
      pools = Array(pools)
      owners = pools.flat_map { _1.owners.to_a }
      ids = owners.map(&:id)
      Ctl::Lot.transaction do
        sold = Ctl::Lot.where(pool_id: pools.map(&:id), status: 'sold').count
        Ctl::Lot.where(pool_id: pools.map(&:id)).delete_all
        # delete_all on purpose: a reset is not an XI being "removed", so nothing is written to the log
        [Ctl::Lineup, Ctl::LineupLog, Ctl::MatchPoint].each { _1.where(ctl_user_id: ids).delete_all }
        Ctl::Edition.where(pool_id: pools.map(&:id)).delete_all # old newspapers go with the old season
        Ctl::User.where(id: ids).update_all(franchise: nil, franchise_price: 0, rtm_used: 0, updated_at: Time.current)
        { teams: ids.size, players: sold }
      end
    end
  end
end
