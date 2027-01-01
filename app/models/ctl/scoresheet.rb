module Ctl
  # One owner's scorecard for one match, sorted the way a cricket scorecard reads.
  class Scoresheet
    PARTS = { bat: 'Batting', bowl: 'Bowling', field: 'Fielding', xi: 'In the XI', franchise: 'Franchise', admin: 'Admin edit' }.freeze

    def self.part(label)
      case label
      when /Playing XI/ then :xi
      when /wicket|maiden|\AEconomy/i then :bowl
      when /catch|stumping|run out|\ABowled|\ALBW/i then :field
      else :bat
      end
    end

    # { bat: points, ... } for one row. An edit by the admin shows up as its own part.
    def self.split(row)
      return { franchise: row.points } unless row.player_id

      sums = Hash.new(0)
      row.breakdown.each { |label, points| sums[part(label)] += points.to_d }
      diff = row.points.to_d - sums.values.sum
      sums[:admin] = diff unless diff.zero?
      sums
    end

    attr_reader :players, :bench, :franchise, :idle

    # rows: this owner's MatchPoint rows of the match. xi: ids of the XI that counted.
    def initialize(rows, squad, xi)
      list = rows.sort_by { -_1.points }
      @players = list.select { _1.player_id && _1.counted }
      @bench = list.select { _1.player_id && !_1.counted }
      @franchise = list.select { !_1.player_id && _1.counted }
      played = list.filter_map(&:player_id)
      @idle = squad.reject { played.include?(_1.id) }.map { [_1, xi.include?(_1.id)] }.sort_by { [_2 ? 0 : 1, _1.name] }
    end

    def counted = players + franchise
    def total = counted.sum(&:points)
    def bench_total = bench.sum(&:points)
    def played = players.size + bench.size

    def parts
      sums = Hash.new(0)
      counted.each { |row| self.class.split(row).each { sums[_1] += _2 } }
      PARTS.keys.filter_map { [_1, sums[_1]] unless sums[_1].zero? }
    end

    # counted players who have figures of this kind, best first
    def card(kind, stat)
      players.select { _1.stats[stat].present? }.map { [_1, self.class.split(_1).fetch(kind, 0)] }.sort_by { -_2 }
    end
  end
end
