module Ctl
  # Title race: plays out the rest of the season thousands of times from each team's scores so far.
  # An estimate for fun, not a promise. Plain Ruby so it can be checked on its own.
  class Race
    WINNERS = 5 # places in the winning zone
    RUNS = 4000
    STEADY = 5 # early on, a team is assumed to be partly average

    # scores: { team_id => [points in match 1, match 2, ...] }, extra: { team_id => admin adjustments }
    # total: matches in the whole season
    def initialize(scores, total:, extra: {})
      @scores = scores
      @extra = extra
      @total = total
    end

    # chances after the first `played` matches: { team_id => { top: 0..100, first: 0..100 } }
    def after(played)
      ids = @scores.keys.sort
      zone = [WINNERS, ids.size].min
      left = [@total - played, 0].max
      history = ids.to_h { [_1, @scores[_1].first(played)] }
      now = ids.to_h { [_1, history[_1].sum.to_f + @extra.fetch(_1, 0).to_f] }
      everyone = history.values.flatten.map(&:to_f)
      mean = everyone.empty? ? 0.0 : everyone.sum / everyone.size
      spread = everyone.size < 2 ? 1.0 : Math.sqrt(everyone.sum { (_1 - mean)**2 } / (everyone.size - 1))
      random = Random.new(1000 + played) # the same numbers every time the page is opened
      bell = -> { Math.sqrt(-2 * Math.log(1 - random.rand)) * Math.cos(2 * Math::PI * random.rand) }
      top = Hash.new(0.0)
      first = Hash.new(0.0)
      runs = left.zero? ? 1 : RUNS
      runs.times do
        finals = ids.map do |id|
          form = (history[id].sum.to_f + STEADY * mean) / (played + STEADY)
          unsure = spread / Math.sqrt(played + STEADY)
          [id, now[id] + (left.zero? ? 0 : left * (form + unsure * bell.()) + Math.sqrt(left) * spread * bell.())]
        end
        share(finals, zone, top)
        share(finals, 1, first)
      end
      ids.to_h { [_1, { top: percent(top[_1] / runs, left, 1), first: percent(first[_1] / runs, left, 0) }] }
    end

    private

    # teams level on points share the places they are level for
    def share(finals, places, tally)
      finals.group_by { _2 }.sort_by { -_1.first }.reduce(places) do |open, (_, group)|
        break open if open <= 0

        part = [open.to_f / group.size, 1.0].min
        group.each { tally[_1.first] += part }
        open - group.size
      end
    end

    # nothing is certain while matches remain
    def percent(chance, left, lowest)
      value = (chance * 100).round
      left.zero? ? value : value.clamp(lowest, 99)
    end
  end
end
