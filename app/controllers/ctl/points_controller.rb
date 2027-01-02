module Ctl
  class PointsController < ApplicationController
    protect_from_forgery with: :exception
    before_action :authenticate_ctl_user!
    layout 'ctl'
    helper CtlHelper
    before_action :require_pool!, except: :update

    # just the league table
    def show
      owners = current_pool.owners.with_attached_photo.includes(:partners).to_a
      rows = Ctl::MatchPoint.where(ctl_user_id: owners.map(&:id))
      totals = rows.where(counted: true).group(:ctl_user_id).sum(:points)
      # points scored by players left out of the XI: shown, never added to the total
      bench = rows.where(counted: false).group(:ctl_user_id).sum(:points)
      @matches = Ctl::Match.order(:played_at).to_a
      latest = @matches.last
      last = latest ? rows.where(counted: true, match_id: latest.match_id).group(:ctl_user_id).sum(:points) : {}
      # where each team stood before the latest match, to show who moved
      before = ranks(owners.to_h { [_1.id, totals.fetch(_1.id, 0) - last.fetch(_1.id, 0)] })
      now = ranks(owners.to_h { [_1.id, totals.fetch(_1.id, 0)] })
      @latest = latest
      @table = owners.map do |u|
        { owner: u, total: totals.fetch(u.id, 0), bench: bench.fetch(u.id, 0), last: last.fetch(u.id, 0),
          rank: now[u.id], moved: @matches.size > 1 ? before[u.id] - now[u.id] : 0 }
      end.sort_by { [_1[:rank], _1[:owner].team_name] }
    end

    # every match of the season grouped by week, or one of them laid out like a scorecard
    def matches
      @owners = current_pool.owners.to_a
      @owner = pick_owner(@owners) || @owners.first
      squad = @owner ? @owner.lots.where(status: 'sold').includes(:player).map(&:player) : []
      @squad_size = squad.size
      rows = Ctl::MatchPoint.where(ctl_user_id: @owner&.id).includes(:player).to_a
      @by_match = rows.group_by(&:match_id)
      @totals = @by_match.transform_values { |list| list.select(&:counted).sum(&:points) }
      @season_bench = rows.reject(&:counted).sum(&:points)
      @adjustments = rows.select { _1.match_id.start_with?('ADJ-') }
      @matches = Ctl::Match.order(:played_at).to_a
      at = @matches.index { _1.match_id == params[:match] }
      return season(rows) unless @owner && at

      @match = @matches[at]
      @number = at + 1
      @earlier = @matches[at - 1] if at.positive?
      @later = @matches[at + 1]
      xi = Ctl::Lineup.counting(@owner.id, @match.played_at)&.player_ids.to_a
      @sheet = Ctl::Scoresheet.new(@by_match.fetch(@match.match_id, []), squad, xi)
    end

    def update
      return head(:forbidden) unless current_ctl_user.admin?

      redirect_to ctl_points_path, notice: "Scored #{Ctl::Scorer.run(params[:match_id].presence)} match(es). #{Ctl::Cricbuzz.usage}."
    rescue StandardError => e
      redirect_to ctl_points_path, alert: e.message
    end

    private

    def season(rows)
      @season = rows.select(&:player).group_by(&:player).map do |player, list|
        used = list.select(&:counted)
        { player: player, matches: list.size, runs: list.sum { _1.stats.dig('batting', 'runs').to_i },
          wickets: list.sum { _1.stats.dig('bowling', 'wickets').to_i },
          catches: list.sum { _1.stats.dig('fielding', 'catches').to_i }, points: used.sum(&:points), bench: (list - used).sum(&:points) }
      end.sort_by { [-_1[:points], -_1[:bench]] }
    end

    # equal points share a place
    def ranks(totals)
      order = totals.values.sort.reverse
      totals.transform_values { order.index(_1) + 1 }
    end

    def pick_owner(owners) = owners.find { _1.id == params[:owner].to_i } || owners.find { _1.id == current_team.id }
  end
end
