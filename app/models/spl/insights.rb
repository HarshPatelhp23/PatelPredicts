require 'csv'

module Spl
  # Season by season and career figures for every auction player, from lib/spl_data.
  module Insights
    def self.blank = { matches: 0, runs: 0, balls: 0, sixes: 0, fours: 0, best: 0, wickets: 0, bowled_balls: 0, given: 0, maidens: 0 }

    # { player key => { season number => figures } }
    def self.seasons(dir = Rails.root.join(Spl::Rating::DIR))
      all = Hash.new { |h, k| h[k] = Hash.new { |x, season| x[season] = blank } }
      Dir.glob(File.join(dir.to_s, 'spl*_{batting,bowling}.csv')).each do |file|
        season = File.basename(file)[/spl(\d+)_/, 1].to_i
        batting = file.end_with?('batting.csv')
        CSV.foreach(file, headers: true, encoding: 'bom|utf-8') do |row|
          name = (row['PlayerName'] || row['Player']).to_s.squish
          next if name.empty?

          line = all[Spl::Rating.key(name)][season]
          line[:matches] = [line[:matches], (row['Mat'] || row['Match']).to_i].max
          if batting
            { runs: 'Runs', balls: 'Balls', sixes: '6s', fours: '4s' }.each { |field, column| line[field] += row[column].to_i }
            line[:best] = [line[:best], row['Highest'].to_i].max
          else
            overs, extra = row['Overs'].to_s.split('.')
            line[:bowled_balls] += overs.to_i * 6 + extra.to_i
            { given: 'Run', wickets: 'Wickets', maidens: 'Maidens' }.each { |field, column| line[field] += row[column].to_i }
          end
        end
      end
      all
    end

    # strike rate, overs and economy are worked out from the totals
    def self.finish(line)
      balls = line[:balls]
      bowled = line[:bowled_balls]
      line.merge(sr: balls.positive? ? (line[:runs] * 100.0 / balls).round(1) : nil,
                 econ: bowled.positive? ? (line[:given] * 6.0 / bowled).round(2) : nil,
                 overs: "#{bowled / 6}#{".#{bowled % 6}" if (bowled % 6).positive?}".to_f)
    end

    def self.career(lines)
      total = lines.each_with_object(blank) do |line, sum|
        sum.each_key { |k| sum[k] = k == :best ? [sum[k], line[k]].max : sum[k] + line[k] }
      end
      finish(total)
    end

    # one hash per player, ready for the page
    def self.players(records = AuctionPlayer.all.to_a)
      data = seasons
      records.map do |player|
        years = Spl::Rating.find(data, player.name) || {}
        bat = player.batting.to_i
        bowl = player.bowling.to_i
        { id: player.id, name: player.name, captain: player.captain?, bat: bat, bowl: bowl,
          rating: Spl::Rating.overall(bat, bowl),
          role: [bat, bowl].min >= 60 ? 'all' : bat >= bowl ? 'bat' : 'bowl',
          career: career(years.values),
          seasons: years.sort.map { |season, line| finish(line).merge(season: season) } }
      end
    end
  end
end
