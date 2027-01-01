module Ctl
  # Turns either Cricbuzz scorecard shape into one format:
  #   current: { "scorecard" => [{ "batsman" => [...], "bowler" => [...] }] }
  #   older:   { "scoreCard" => [{ "batTeamDetails" => {...}, "bowlTeamDetails" => {...} }] }
  module Scorecard
    def self.parse(json)
      innings = Array(json['scorecard'].presence || json['scoreCard'])
      innings.first(2).map do |i| # super overs do not score
        bats = i['batsman'] || i.dig('batTeamDetails', 'batsmenData')&.values
        bowls = i['bowler'] || i.dig('bowlTeamDetails', 'bowlersData')&.values
        { 'batting' => Array(bats).map { batter(_1) }, 'bowling' => Array(bowls).map { bowler(_1) } }
      end.reject { _1['batting'].empty? && _1['bowling'].empty? }
    end

    def self.batter(b)
      { 'id' => (b['id'] || b['batId']).to_i, 'name' => (b['name'] || b['batName']).to_s,
        'nickname' => (b['nickname'] || b['batShortName']).to_s,
        'runs' => b['runs'].to_i, 'balls' => b['balls'].to_i, 'fours' => b['fours'].to_i, 'sixes' => b['sixes'].to_i,
        'sr' => (b['strkrate'] || b['strikeRate']).to_f.round(1),
        'out' => (b['outdec'] || b['outDesc']).to_s.strip,
        # only the older shape carries ids for the people involved in a wicket
        'code' => b['wicketCode'].to_s, 'bowler_id' => b['bowlerId'].to_i, 'fielder_id' => b['fielderId1'].to_i }
    end

    def self.bowler(b)
      { 'id' => (b['id'] || b['bowlerId']).to_i, 'name' => (b['name'] || b['bowlName']).to_s,
        'nickname' => (b['nickname'] || b['bowlShortName']).to_s,
        'overs' => b['overs'].to_s, 'maidens' => b['maidens'].to_i, 'runs' => b['runs'].to_i,
        'wickets' => b['wickets'].to_i, 'economy' => b['economy'].to_f.round(1) }
    end
  end
end
