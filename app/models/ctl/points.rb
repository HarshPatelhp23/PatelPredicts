module Ctl
  # Rulebook points for one parsed scorecard. Plain Ruby, no database or API.
  class Points
    NOT_A_DUCK = /\A(|not out|batting|retd hurt|retired hurt|retired not out|absent.*)\z/i

    def initialize(innings)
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

      lines = [['Playing XI', 4]]
      stats = {}
      bats.each { batting(_1, lines, stats) }
      bowls.each { bowling(_1, lines, stats) }
      fielding(id, lines, stats)
      { points: lines.sum(&:last), breakdown: lines, stats: stats }
    end

    private

    def count(n, one, many = "#{one}s") = "#{n} #{n == 1 ? one : many}"

    def add(lines, label, points) = (lines << [label, points] unless points.zero?)

    def batting(b, lines, stats)
      batted = b['balls'].positive? || !b['out'].empty?
      return unless batted

      runs = b['runs']
      stats['batting'] = b.slice('runs', 'balls', 'fours', 'sixes', 'sr', 'out')
      add(lines, count(runs, 'run'), runs)
      add(lines, count(b['fours'], 'four'), 2 * b['fours'])
      add(lines, count(b['sixes'], 'six', 'sixes'), 4 * b['sixes'])
      add(lines, '30-run bonus', 4) if runs >= 30
      add(lines, 'Fifty', 4) if runs >= 50
      add(lines, '50-run bonus', 8) if runs >= 50
      add(lines, 'Hundred', 8) if runs >= 100
      add(lines, '100-run bonus', 10) if runs >= 100
      add(lines, 'Duck', -5) if runs.zero? && !b['out'].match?(NOT_A_DUCK)
    end

    def bowling(b, lines, stats)
      wickets = b['wickets']
      stats['bowling'] = b.slice('overs', 'maidens', 'runs', 'wickets', 'economy')
      add(lines, count(wickets, 'wicket'), 25 * wickets)
      add(lines, count(b['maidens'], 'maiden'), 10 * b['maidens'])
      { 3 => 5, 4 => 8, 5 => 10 }.each { |mark, bonus| add(lines, "#{mark}-wicket bonus", bonus) if wickets >= mark }
    end

    def fielding(id, lines, stats)
      f = @fielding.fetch(id, nil) or return
      stats['fielding'] = f.select { _2.positive? }
      add(lines, "Bowled bonus x#{f['bowled']}", 8 * f['bowled'])
      add(lines, "LBW bonus x#{f['lbw']}", 8 * f['lbw'])
      add(lines, count(f['catches'], 'catch', 'catches'), 8 * f['catches'])
      add(lines, count(f['stumpings'], 'stumping'), 12 * f['stumpings'])
      add(lines, count(f['runouts'], 'run out'), 10 * f['runouts'])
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
