module Ctl
  # Fetches finished matches once, stores the scorecard, then writes every owner's points.
  # Run by hand: rake ctl:score (there are no background jobs).
  class Scorer
    # The rulebook has no "pick an XI" rule; set CTL_COUNT_FULL_SQUAD=1 to count every squad player
    def self.full_squad? = ENV['CTL_COUNT_FULL_SQUAD'] == '1'

    def self.fixtures
      list = Ctl::Cricbuzz.get("/series/v1/#{Ctl::Cricbuzz.series}")['matchDetails']
      list.to_a.flat_map { _1.dig('matchDetailsMap', 'match').to_a }.map { _1['matchInfo'] }
    end

    # Scores new completed matches. Pass an id to fetch one again after a correction.
    def self.run(only = nil)
      done = Ctl::Match.pluck(:match_id)
      list = fixtures.select do |m|
        id = m['matchId'].to_s
        m['state'] == 'Complete' && (only ? id == only.to_s : !done.include?(id))
      end
      count = list.sort_by { _1['startDate'].to_i }.count { fetch(_1, fresh: !only.nil?) }
      print_papers
      count
    end

    def self.fetch(info, fresh: false)
      id = info['matchId'].to_s
      card = Ctl::Scorecard.parse(Ctl::Cricbuzz.get("/mcenter/v1/#{id}/scard", fresh: fresh))
      if card.empty? # abandoned, or not published yet: try again next run
        Ctl::Cricbuzz.redis.del("ctl:cache:/mcenter/v1/#{id}/scard")
        return false unless info['status'].to_s.match?(/abandon|no result/i)
      end

      match = Ctl::Match.find_or_initialize_by(match_id: id)
      match.update!(title: "#{info.dig('team1', 'teamSName')} v #{info.dig('team2', 'teamSName')}",
                    result: info['status'], played_at: Time.at(info['startDate'].to_i / 1000), card: { 'innings' => card })
      award(match)
      announce(match)
      true
    end

    # save any finished week's newspaper. A problem here must never stop scoring.
    def self.print_papers
      Ctl::Edition.print_all
    rescue StandardError => e
      Rails.logger.warn("Patel Times not printed: #{e.message}")
    end

    # tell every team what it scored in this match
    def self.announce(match)
      Ctl::User.owners.where.not(pool_id: nil).each do |owner|
        mine = Ctl::MatchPoint.where(ctl_user_id: owner.id, counted: true)
        got = Ctl::Rules.tidy(mine.where(match_id: match.match_id).sum(:points))
        Ctl::Push.notify(owner.id, "#{match.title}: #{got} points",
                         "#{owner.team_name} scored #{got}. Season total #{Ctl::Rules.tidy(mine.sum(:points))}.", path: '/ctl/points')
      end
    end

    # Rebuild all points from stored scorecards: no API calls
    def self.recalculate = Ctl::Match.order(:played_at).each { award(_1) }.size

    def self.award(match)
      rules = Ctl::Rules.current
      points = Ctl::Points.new(match.card['innings'].to_a, rules)
      win = rules.fetch('franchise_win')
      Ctl::MatchPoint.transaction do
        Ctl::MatchPoint.where(match_id: match.match_id).delete_all
        Ctl::User.owners.each do |owner|
          row = { ctl_user_id: owner.id, match_id: match.match_id, title: match.title }
          franchise = Ctl::FRANCHISES[owner.franchise]
          if franchise && !win.zero? && match.result.to_s.include?("#{franchise} won")
            Ctl::MatchPoint.create!(row.merge(points: win, breakdown: [["#{franchise} won", win]]))
          end

          # that week's XI (or the last one sent) counts
          xi = Ctl::Lineup.counting(owner.id, match.played_at)
          owner.lots.where(status: 'sold').includes(:player).each do |lot|
            result = points.for(lot.player.cricbuzz_player_id) or next
            counted = full_squad? || !!xi&.player_ids&.include?(lot.player_id)
            Ctl::MatchPoint.create!(row.merge(result, player_id: lot.player_id, counted: counted))
          end
        end
      end
    end
  end
end
