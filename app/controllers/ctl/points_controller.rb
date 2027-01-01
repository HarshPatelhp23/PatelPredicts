module Ctl
  class PointsController < ApplicationController
    protect_from_forgery with: :exception
    before_action :authenticate_ctl_user!
    layout 'ctl'
    helper CtlHelper

    def show
      counted = Ctl::MatchPoint.where(counted: true)
      franchise = counted.where(player_id: nil).group(:ctl_user_id).sum(:points)
      players = counted.where.not(player_id: nil).group(:ctl_user_id).sum(:points)
      @table = Ctl::User.owners.map do |u|
        { owner: u, franchise: franchise.fetch(u.id, 0), players: players.fetch(u.id, 0),
          total: franchise.fetch(u.id, 0) + players.fetch(u.id, 0) }
      end.sort_by { -_1[:total] }
      @owner = Ctl::User.owners.find_by(id: params[:owner]) || Ctl::User.owners.find_by(id: current_ctl_user.id) || @table.first&.dig(:owner)

      rows = Ctl::MatchPoint.where(ctl_user_id: @owner&.id).includes(:player).to_a
      info = Ctl::Match.where(match_id: rows.map(&:match_id)).index_by(&:match_id)
      @matches = rows.group_by(&:match_id).map { |id, list| [info[id], list.sort_by { -_1.points }] }
                     .sort_by { |match, list| match&.played_at || list.first.created_at }.reverse
      @season = rows.select(&:player).group_by(&:player).map do |player, list|
        used = list.select(&:counted)
        { player: player, matches: list.size, runs: list.sum { _1.stats.dig('batting', 'runs').to_i },
          wickets: list.sum { _1.stats.dig('bowling', 'wickets').to_i },
          catches: list.sum { _1.stats.dig('fielding', 'catches').to_i }, points: used.sum(&:points) }
      end.sort_by { -_1[:points] }
    end

    def update
      return head(:forbidden) unless current_ctl_user.admin?

      redirect_to ctl_points_path, notice: "Scored #{Ctl::Scorer.run(params[:match_id].presence)} match(es). #{Ctl::Cricbuzz.usage}."
    rescue StandardError => e
      redirect_to ctl_points_path, alert: e.message
    end
  end
end
