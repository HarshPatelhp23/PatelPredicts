require 'csv'

module Spl
  # Ratings for a small ground and six-over matches, from lib/spl_data/spl<N>_batting.csv and _bowling.csv.
  # Batting is mostly six hitting and strike rate. For bowling, 12 runs an over is good.
  # Change the numbers below to change the ratings, then run: bin/rails spl:rate
  class Rating
    DIR = 'lib/spl_data'.freeze
    # newer seasons count for more; a season not listed here counts like the newest one
    WEIGHTS = { 4 => 0.25, 5 => 0.3, 6 => 0.4, 7 => 0.5, 8 => 0.65, 9 => 0.8, 10 => 1.0 }.freeze
    # two spellings of one person
    ALIASES = { 'jayraj' => 'jayrajsinh dodiya', 'kirtan' => 'kirtan patel' }.freeze
    FLOOR = 30
    CEILING = 99

    Card = Struct.new(:name, :seasons, :inns, :runs, :balls, :sixes, :bowled, :overs_balls, :given, :wickets, :batting, :bowling, keyword_init: true) do
      def strike_rate = balls.positive? ? (runs * 100.0 / balls).round : nil
      def economy = overs_balls.positive? ? (given * 6.0 / overs_balls).round(1) : nil
      def overall = Spl::Rating.overall(batting, bowling)
    end

    # an all-rounder's second skill counts, but the stronger one counts most
    def self.overall(batting, bowling)
      low, high = [batting.to_i, bowling.to_i].minmax
      (high * 0.7 + low * 0.3).round
    end

    def self.key(name)
      plain = name.to_s.downcase.sub(/\Ac51\s+/, '').squish
      ALIASES.fetch(plain, plain)
    end

    def self.load(dir = Rails.root.join(DIR))
      totals = Hash.new { |h, k| h[k] = { name: nil, seasons: [], raw: Hash.new(0), weighted: Hash.new(0.0) } }
      files = Dir.glob(File.join(dir.to_s, 'spl*_{batting,bowling}.csv')).sort_by { _1[/spl(\d+)_/, 1].to_i }
      files.each do |file|
        season = File.basename(file)[/spl(\d+)_/, 1].to_i
        weight = WEIGHTS.fetch(season, 1.0)
        CSV.foreach(file, headers: true, encoding: 'bom|utf-8') do |row|
          name = (row['PlayerName'] || row['Player']).to_s.squish
          next if name.empty?

          player = totals[key(name)]
          player[:name] = name # the latest spelling wins
          player[:seasons] |= [season]
          values = file.end_with?('batting.csv') ? batting_row(row) : bowling_row(row)
          values.each do |field, value|
            player[:raw][field] += value
            player[:weighted][field] += value * weight
          end
        end
      end
      totals.transform_values { card(_1) }
    end

    def self.batting_row(row)
      { inns: row['Inns'].to_i, runs: row['Runs'].to_i, balls: row['Balls'].to_i, sixes: row['6s'].to_i }
    end

    def self.bowling_row(row)
      overs, extra = row['Overs'].to_s.split('.')
      { bowled: row['Ing'].to_i, overs_balls: overs.to_i * 6 + extra.to_i, given: row['Run'].to_i,
        wickets: row['Wickets'].to_i, maidens: row['Maidens'].to_i }
    end

    def self.card(player)
      raw = player[:raw]
      Card.new(name: player[:name], seasons: player[:seasons].sort,
               inns: raw[:inns], runs: raw[:runs], balls: raw[:balls], sixes: raw[:sixes],
               bowled: raw[:bowled], overs_balls: raw[:overs_balls], given: raw[:given], wickets: raw[:wickets],
               batting: batting_score(player[:weighted]), bowling: bowling_score(player[:weighted]))
    end

    # Each measure starts from an ordinary player's figure, so one lucky over or innings cannot top the list
    def self.batting_score(w)
      return FLOOR if w[:balls].zero?

      six_per_ball = (w[:sixes] + 12 * 0.12) / (w[:balls] + 12)
      six_per_inns = (w[:sixes] + 2 * 0.8) / (w[:inns] + 2)
      strike_rate = (w[:runs] + 12 * 1.3) * 100 / (w[:balls] + 12)
      runs_per_inns = (w[:runs] + 2 * 8) / (w[:inns] + 2)
      score(0.25 * part(six_per_ball, 0.0, 0.32) + 0.35 * part(six_per_inns, 0.0, 3.5) +
            0.25 * part(strike_rate, 80, 230) + 0.15 * part(runs_per_inns, 0, 30))
    end

    # A bowler gets one over a match on a small ground, so wickets and maidens count for most.
    # Totals are season-weighted (recent seasons count more); economy separates bowlers with similar hauls.
    def self.bowling_score(w)
      return FLOOR if w[:overs_balls].zero?

      haul = w[:wickets]
      strike = (w[:wickets] + 2 * 0.3) / (w[:bowled] + 2) # wickets per match bowled
      maidens = w[:maidens]
      economy = (w[:given] + 12 * 2) * 6 / (w[:overs_balls] + 12) # starts from 12 an over
      score(0.5 * part(haul, 0.0, 11.0) + 0.2 * part(strike, 0.0, 0.9) + 0.18 * part(maidens, 0.0, 2.8) +
            0.12 * part(economy, 17.0, 7.0))
    end

    def self.part(value, worst, best) = ((value - worst) / (best - worst).to_f).clamp(0.0, 1.0)
    def self.score(fraction) = (FLOOR + (CEILING - FLOOR) * fraction.clamp(0.0, 1.0)).round

    # The season figures for an auction player. A one-word name also matches a single full name.
    def self.find(cards, name)
      wanted = key(name)
      return cards[wanted] if cards[wanted]
      return if wanted.include?(' ')

      matches = cards.keys.select { _1.split.first == wanted }
      cards[matches.first] if matches.one?
    end

    # writes batting and bowling on the auction players who appear in the season files
    def self.apply!(save: true)
      cards = self.load
      rated, unknown = [], []
      AuctionPlayer.order(:name).each do |player|
        card = find(cards, player.name)
        next unknown << player.name unless card

        player.update_columns(batting: card.batting, bowling: card.bowling, updated_at: Time.current) if save
        rated << [player, card]
      end
      Spl::AuctionFloor.ping if save && rated.any?
      { rated: rated, unknown: unknown, cards: cards }
    end
  end
end
