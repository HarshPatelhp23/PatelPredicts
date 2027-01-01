module Ctl
  # The Patel Times: works out one week's news from the points already stored.
  # The result is plain data (names and numbers) that Ctl::Edition saves.
  class Times
    LEADS = ['%{team} run riot', '%{team} own the week', 'All hail %{team}', '%{team} leave the rest chasing', 'Nobody could stop %{team}'].freeze

    # a headline for each team, chosen by what happened to it
    HEADLINES = {
      winner: ['%{team} on top of the world', 'Take a bow, %{team}', '%{team} paint the town', 'Crown fits %{team} nicely'],
      bottom: ['%{team} go missing', 'Search party sent for %{team}', '%{team} forget to turn up', '%{team} bring a spoon to a sword fight'],
      climber: ['%{team} take the lift up', 'Look who is climbing: %{team}', '%{team} find fifth gear', 'Move over, %{team} are coming'],
      slider: ['%{team} slip on a banana skin', 'Trouble in the %{team} camp', '%{team} lose their footing', 'Alarm bells at %{team}'],
      blank: ['Silence from %{team}', '%{team} draw a blank', 'Nothing to report from %{team}', '%{team} take the week off'],
      strong: ['%{team} keep the engine humming', 'Another solid shift by %{team}', '%{team} mean business', 'Quietly dangerous: %{team}'],
      steady: ['%{team} hold their nerve', 'Steady as she goes for %{team}', '%{team} stay in the hunt', 'Work to do at %{team}']
    }.freeze

    def self.week_of(match) = Ctl::Lineup.week_of(match.played_at)

    # weeks with scored matches that are over, oldest first. A new paper appears each Monday.
    def self.weeks(matches = Ctl::Match.order(:played_at).to_a)
      matches.map { week_of(_1) }.uniq.select { _1 < Ctl::Lineup.week_of(Time.current) }
    end

    attr_reader :data

    def initialize(pool, week, matches: Ctl::Match.order(:played_at).to_a)
      @week = week
      this_week = matches.select { self.class.week_of(_1) == week }
      @owners = pool.owners.order(:id).to_a.index_by(&:id)
      rows = Ctl::MatchPoint.where(ctl_user_id: @owners.keys, match_id: this_week.map(&:match_id)).includes(:player).to_a
      @prices = pool.lots.where(status: 'sold').pluck(:ctl_user_id, :player_id, :price).to_h { [[_1, _2], _3] }
      @players = players(rows) # one line per team and player for the whole week

      table = standings(matches, this_week)
      scores = @owners.keys.to_h { |id| [id, num(rows.select { _1.ctl_user_id == id && _1.counted }.sum(&:points))] }
      order = @owners.keys.sort_by { [-scores[_1], @owners[_1].team_name] }
      stories = order.map { story(_1, scores, order, table) }

      @data = {
        week: week.iso8601, from: week.strftime('%-d %b'), to: (week + 6).strftime('%-d %b %Y'),
        matches: this_week.map { { title: _1.title, result: _1.result.to_s } },
        stories: stories,
        standings: @owners.keys.sort_by { [table[_1][:rank], @owners[_1].team_name] }.map { team(_1).merge(table[_1]) },
        star: @players.select { _1[:counted] && _1[:points].positive? }.max_by { _1[:points] },
        blunder: @players.select { !_1[:counted] && _1[:points].positive? }.max_by { _1[:points] },
        pricey: priciest_flop,
        best: @players.select { _1[:points].positive? }.sort_by { [-_1[:points], _1[:player]] }.first(11),
        zone: zone(table)
      }
    end

    private

    def num(value) = value.to_f.round(2)

    def team(id) = { id: id, team: @owners[id].team_name, owner: @owners[id].name }

    def players(rows)
      rows.select(&:player).group_by { [_1.ctl_user_id, _1.player_id, _1.counted] }.map do |(owner, player, counted), list|
        team(owner).merge(player: list.first.player.name, points: num(list.sum(&:points)), counted: counted,
                          price: @prices[[owner, player]].to_i,
                          runs: list.sum { _1.stats.dig('batting', 'runs').to_i }, wickets: list.sum { _1.stats.dig('bowling', 'wickets').to_i })
      end
    end

    # the league table at the end of this week (with admin corrections made by then), against the week before
    def standings(matches, this_week)
      upto = matches.select { self.class.week_of(_1) <= @week }.map(&:match_id)
      totals = lambda do |ids, cutoff|
        rows = Ctl::MatchPoint.where(ctl_user_id: @owners.keys, counted: true)
        sums = rows.where(match_id: ids).or(rows.where("match_id LIKE 'ADJ-%' AND created_at < ?", cutoff)).group(:ctl_user_id).sum(:points)
        @owners.keys.to_h { [_1, num(sums.fetch(_1, 0))] }
      end
      ranks = ->(t) { order = t.values.sort.reverse; t.transform_values { order.index(_1) + 1 } }
      now = totals.(upto, (@week + 7).in_time_zone(Ctl::Lineup::ZONE))
      earlier = upto - this_week.map(&:match_id)
      before = ranks.(totals.(earlier, @week.in_time_zone(Ctl::Lineup::ZONE)))
      places = ranks.(now)
      @owners.keys.to_h { [_1, { total: now[_1], rank: places[_1], moved: earlier.any? ? before[_1] - places[_1] : 0 }] }
    end

    def story(id, scores, order, table)
      mine = @players.select { _1[:id] == id }
      played = mine.select { _1[:counted] }.sort_by { [-_1[:points], _1[:player]] }
      benched = mine.reject { _1[:counted] }
      points = scores[id]
      place = order.index(id) + 1
      moved = table[id][:moved]
      kind = if points.zero? then :blank
             elsif place == 1 then :winner
             elsif place == order.size then :bottom
             elsif moved >= 2 then :climber
             elsif moved <= -2 then :slider
             elsif place <= Ctl::Race::WINNERS then :strong
             else :steady
             end
      headline = HEADLINES[kind][(@week.cweek + id) % HEADLINES[kind].size]
      team(id).merge(table[id]).merge(
        points: points, place: place, kind: kind, headline: format(headline, team: @owners[id].team_name),
        played: played.size, star: played.first, dud: (played.last if played.size > 1),
        benched: benched.select { _1[:points].positive? }.max_by { _1[:points] },
        wasted: num(benched.sum { _1[:points] })
      )
    end

    # among the twenty dearest players who played, the one who gave the least
    def priciest_flop
      list = @players.select { _1[:counted] }
      dear = list.max_by(list.size.clamp(1, 20)) { _1[:price] }
      dear.min_by { [_1[:points], -_1[:price]] }
    end

    def zone(table)
      order = @owners.keys.sort_by { [table[_1][:rank], @owners[_1].team_name] }
      return if order.size <= Ctl::Race::WINNERS

      inside, outside = order.values_at(Ctl::Race::WINNERS - 1, Ctl::Race::WINNERS)
      { inside: @owners[inside].team_name, outside: @owners[outside].team_name, gap: num(table[inside][:total] - table[outside][:total]) }
    end
  end
end
