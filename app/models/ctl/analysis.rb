module Ctl
  # An owner's squad form: who is scoring from the bench and what next week's best XI looks like
  class Analysis
    Line = Struct.new(:player, :matches, :total, :form, :history, :in_xi, keyword_init: true)

    attr_reader :lines

    # rows: this owner's player MatchPoint rows, oldest first
    def initialize(players, rows, xi_ids)
      by_player = rows.group_by(&:player_id)
      @lines = players.map do |p|
        history = by_player.fetch(p.id, []).map { Ctl::Rules.tidy(_1.points) }
        last = history.last(3)
        Line.new(player: p, matches: history.size, total: history.sum, history: history.last(8),
                 form: last.empty? ? 0.0 : (last.sum.to_f / last.size).round(1), in_xi: xi_ids.include?(p.id))
      end.sort_by { [-_1.form, -_1.total] }
    end

    # bench players in better form than the weakest of the same role in the XI
    def swaps
      lines.reject(&:in_xi).filter_map do |bench|
        weakest = lines.select { _1.in_xi && _1.player.role == bench.player.role }.min_by(&:form)
        [bench, weakest] if weakest && bench.form > weakest.form
      end.first(5)
    end

    def suggested
      pick(lines) || pick(lines.sort_by { [_1.player.foreigner ? 1 : 0, -_1.form] })
    end

    private

    def pick(order)
      xi = []
      add = lambda do |line|
        next if xi.size == 11 || xi.include?(line) || (line.player.foreigner && xi.count { _1.player.foreigner } >= Ctl::Lineup::MAX_OVERSEAS)

        xi << line
      end
      Ctl::Lineup::MINIMUM.each do |role, min|
        order.each { |line| add.(line) if line.player.role == role && xi.count { _1.player.role == role } < min }
      end
      order.each { add.(_1) }
      legal = xi.size == 11 && Ctl::Lineup::MINIMUM.all? { |role, min| xi.count { _1.player.role == role } >= min }
      xi if legal
    end
  end
end
