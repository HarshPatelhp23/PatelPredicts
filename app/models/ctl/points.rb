module Ctl
  # Rulebook points for one parsed scorecard. Plain Ruby, no database or API.
  class Points
    # who qualifies for the strike rate and economy bonuses
    SR_MIN_BALLS = 16
    ECONOMY_MIN_BALLS = 13 # more than 2 overs

    NOT_A_DUCK = /\A(|not out|batting|retd hurt|retired hurt|retired not out|absent.*)\z/i

    # rules: see Ctl::Rules
    def initialize(innings, rules = Ctl::Rules::DEFAULTS)
      @rules = rules
      @innings = innings
      @fielding = Hash.new { |h, k| h[k] = { 'catches' => 0, 'stumpings' => 0, 'runouts' => 0, 'bowled' => 0, 'lbw' => 0 } }
      innings.each_with_index do |card, i|
        # fielders come from the other side: its batters, plus this innings' bowlers
        pool = card['bowling'] + innings.each_with_index.reject { _2 == i }.flat_map { _1.first['batting'] }
        card['batting'].each { wicket(_1, pool) }
      end
    end

    # nil when the player is not on the scorecard
    def for(id)
      bats = @innings.flat_map { _1['batting'] }.select { _1['id'] == id }
      bowls = @innings.flat_map { _1['bowling'] }.select { _1['id'] == id }
      return if id.zero? || (bats.empty? && bowls.empty?)

      lines = []
      add(lines, 'Playing XI', rule('playing_xi'))
      stats = {}
      bats.each { batting(_1, lines, stats) }
      bowls.each { bowling(_1, lines, stats) }
      fielding(id, lines, stats)
      { points: Ctl::Rules.tidy(lines.sum(&:last)), breakdown: lines, stats: stats }
    end

    private

    def count(n, one, many = "#{one}s") = "#{n} #{n == 1 ? one : many}"

    def add(lines, label, points) = (lines << [label, Ctl::Rules.tidy(points)] unless points.zero?)

    def rule(key) = @rules.fetch(key)

    def batting(b, lines, stats)
      batted = b['balls'].positive? || !b['out'].empty?
      return unless batted

      runs = b['runs']
      stats['batting'] = b.slice('runs', 'balls', 'fours', 'sixes', 'sr', 'out')
      add(lines, count(runs, 'run'), rule('run') * runs)
      add(lines, count(b['fours'], 'four'), rule('four') * b['fours'])
      add(lines, count(b['sixes'], 'six', 'sixes'), rule('six') * b['sixes'])
      milestone(lines, runs, 100 => ['Century bonus', 'runs_100'], 50 => ['50-run bonus', 'runs_50'], 30 => ['30-run bonus', 'runs_30'])
      add(lines, 'Duck', rule('duck')) if runs.zero? && !b['out'].match?(NOT_A_DUCK)
      strike_rate(lines, runs, b['balls'])
    end

    # steps run from the highest down, and only the first one reached pays
    def milestone(lines, value, steps)
      _, (label, key) = steps.find { |mark, _| value >= mark }
      add(lines, label, rule(key)) if key
    end

    def strike_rate(lines, runs, balls)
      return if balls < SR_MIN_BALLS

      rate = runs * 100.0 / balls
      key = if rate < 100 then 'sr_below_100'
            elsif rate > 200 then 'sr_200'
            elsif rate > 170 then 'sr_170'
            elsif rate > 150 then 'sr_150'
            elsif rate >= 135 then 'sr_135'
            end
      add(lines, "Strike rate #{rate.round(1)}", rule(key)) if key
    end

    def bowling(b, lines, stats)
      wickets = b['wickets']
      stats['bowling'] = b.slice('overs', 'maidens', 'runs', 'wickets', 'economy')
      add(lines, count(wickets, 'wicket'), rule('wicket') * wickets)
      add(lines, count(b['maidens'], 'maiden'), rule('maiden') * b['maidens'])
      milestone(lines, wickets, 5 => ['5-wicket bonus', 'wickets_5'], 4 => ['4-wicket bonus', 'wickets_4'], 3 => ['3-wicket bonus', 'wickets_3'])
      economy(lines, b)
    end

    def economy(lines, b)
      overs, extra = b['overs'].to_s.split('.')
      balls = overs.to_i * 6 + extra.to_i
      return if balls < ECONOMY_MIN_BALLS

      rate = b['runs'] * 6.0 / balls
      key = if rate <= 3 then 'eco_3'
            elsif rate <= 5 then 'eco_5'
            elsif rate <= 6 then 'eco_6'
            elsif rate > 12 then 'eco_above_12'
            elsif rate >= 9 then 'eco_9'
            end
      add(lines, "Economy #{rate.round(2)}", rule(key)) if key
    end

    def fielding(id, lines, stats)
      f = @fielding.fetch(id, nil) or return
      stats['fielding'] = f.select { _2.positive? }
      add(lines, "Bowled bonus x#{f['bowled']}", rule('bowled') * f['bowled'])
      add(lines, "LBW bonus x#{f['lbw']}", rule('lbw') * f['lbw'])
      add(lines, count(f['catches'], 'catch', 'catches'), rule('catch') * f['catches'])
      milestone(lines, f['catches'], 5 => ['5-catch bonus', 'catches_5'], 4 => ['4-catch bonus', 'catches_4'], 3 => ['3-catch bonus', 'catches_3'])
      add(lines, count(f['stumpings'], 'stumping'), rule('stumping') * f['stumpings'])
      add(lines, count(f['runouts'], 'run out'), rule('run_out') * f['runouts'])
    end

    def credit(id, kind) = (@fielding[id][kind] += 1 if id && id.positive?)

    def wicket(b, pool)
      text = b['out']
      find = ->(name) { lookup(name, pool) }
      case text
      when /\Ac (?:and|&) b (.+)/i then credit(b['bowler_id'].nonzero? || find.($1), 'catches')
      when /\Ac (.+?) b (.+)/i then credit(b['fielder_id'].nonzero? || find.($1), 'catches')
      when /\Ast (.+?) b /i then credit(b['fielder_id'].nonzero? || find.($1), 'stumpings')
      when /\Albw (?:b )?(.+)/i then credit(b['bowler_id'].nonzero? || find.($1), 'lbw')
      when /\Ab (.+)/i then credit(b['bowler_id'].nonzero? || find.($1), 'bowled')
      when /\Arun out \((.+)\)/i then $1.split('/').each { credit(find.(_1), 'runouts') }
      end
    end

    # Scorecards often print surnames only. A name that fits two players scores for nobody.
    def lookup(token, pool)
      token = token.gsub(/\(.*?\)|†|\[.*?\]/, '').strip.downcase
      return if token.empty?

      tests = [
        ->(p) { p['name'].downcase == token || p['nickname'].downcase == token },
        ->(p) { p['name'].downcase.end_with?(" #{token}") },
        ->(p) { p['name'].split.last.to_s.downcase == token.split.last && p['name'][0].to_s.downcase == token[0] }
      ]
      tests.each do |test|
        ids = pool.select(&test).map { _1['id'] }.uniq
        return ids.first if ids.size == 1
        return if ids.size > 1
      end
      nil
    end
  end
end
