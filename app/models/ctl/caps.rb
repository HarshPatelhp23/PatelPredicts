module Ctl
  # Orange cap (runs) and purple cap (wickets), built from stored scorecards: no API calls
  module Caps
    Row = Struct.new(:id, :name, :matches, :runs, :balls, :fours, :sixes, :wickets, :conceded, :bowled, keyword_init: true) do
      def strike_rate = balls.zero? ? 0.0 : (runs * 100.0 / balls).round(1)
      def economy = bowled.zero? ? 0.0 : (conceded * 6.0 / bowled).round(2)
    end

    def self.players(cards)
      rows = {}
      cards.each do |card|
        seen = {}
        card['innings'].to_a.each do |innings|
          (innings['batting'] + innings['bowling']).each do |entry|
            next if entry['id'].to_i.zero?

            rows[entry['id']] ||= Row.new(id: entry['id'], name: entry['name'], matches: 0, runs: 0, balls: 0, fours: 0, sixes: 0, wickets: 0, conceded: 0, bowled: 0)
            seen[entry['id']] = true
          end
          innings['batting'].each do |b|
            row = rows[b['id']] or next
            row.runs += b['runs']
            row.balls += b['balls']
            row.fours += b['fours']
            row.sixes += b['sixes']
          end
          innings['bowling'].each do |b|
            row = rows[b['id']] or next
            whole, part = b['overs'].to_s.split('.')
            row.wickets += b['wickets']
            row.conceded += b['runs']
            row.bowled += whole.to_i * 6 + part.to_i
          end
        end
        seen.each_key { rows[_1].matches += 1 }
      end
      rows.values
    end

    def self.orange(rows) = rows.select { _1.runs.positive? }.sort_by { [-_1.runs, -_1.strike_rate] }.first(25)
    def self.purple(rows) = rows.select { _1.wickets.positive? }.sort_by { [-_1.wickets, _1.economy] }.first(25)
  end
end
