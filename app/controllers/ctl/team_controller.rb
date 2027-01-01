module Ctl
  class TeamController < ApplicationController
    protect_from_forgery with: :exception
    before_action :authenticate_ctl_user!
    layout 'ctl'
    helper CtlHelper

    def show
      @squad = squad.sort_by { [Ctl::Lineup::MINIMUM.keys.index(_1.role).to_i, _1.name] }
      @open = Ctl::Lineup.open?
      @week = Ctl::Lineup.target_week
      saved = Ctl::Lineup.for_week(current_ctl_user.id, @week)
      @sent = saved&.week_start == @week
      @xi = params[:pick].present? && @open ? params[:pick].to_s.split(',').map(&:to_i) : saved&.player_ids.to_a
    end

    def create
      return redirect_to(ctl_team_path, alert: 'The XI window is open on Saturday and Sunday only') unless Ctl::Lineup.open?

      week = Ctl::Lineup.target_week
      lineup = Ctl::Lineup.find_or_initialize_by(ctl_user_id: current_ctl_user.id, week_start: week)
      lineup.assign_attributes(player_ids: Array(params[:player_ids]).map(&:to_i).uniq, created_at: Time.current)
      if lineup.save
        redirect_to ctl_team_path, notice: "XI saved for the week of #{week.strftime('%-d %b')}"
      else
        redirect_to ctl_team_path, alert: lineup.errors.full_messages.to_sentence
      end
    end

    # every owner's XI, week by week
    def weeks
      current = Ctl::Lineup.week_of(Time.current)
      first = Ctl::Lineup.minimum(:week_start)
      @weeks = first && first <= current ? (first..current).step(7).to_a.reverse : [current]
      @week = @weeks.find { _1.to_s == params[:week] } || @weeks.first
      from = @week.in_time_zone(Ctl::Lineup::ZONE)
      ids = Ctl::Match.where(played_at: from...(from + 7.days)).pluck(:match_id)
      points = Ctl::MatchPoint.where(match_id: ids, counted: true).where.not(player_id: nil).group(:ctl_user_id, :player_id).sum(:points)
      players = Ctl::Player.all.index_by(&:id)
      @teams = Ctl::User.owners.map do |owner|
        xi = Ctl::Lineup.for_week(owner.id, @week)
        list = xi ? xi.player_ids.filter_map { players[_1] } : []
        { owner: owner, carried: xi && xi.week_start != @week,
          players: list.map { [_1, points.fetch([owner.id, _1.id], 0)] },
          total: points.sum { |(uid, _), v| uid == owner.id ? v : 0 } }
      end.sort_by { -_1[:total] }
    end

    def analysis
      players = squad
      rows = Ctl::MatchPoint.where(ctl_user_id: current_ctl_user.id).where.not(player_id: nil).to_a
      info = Ctl::Match.where(match_id: rows.map(&:match_id).uniq).index_by(&:match_id)
      rows.sort_by! { info[_1.match_id]&.played_at || _1.created_at }
      xi = Ctl::Lineup.for_week(current_ctl_user.id, Ctl::Lineup.target_week)
      @analysis = Ctl::Analysis.new(players, rows, xi&.player_ids.to_a)
      @weekly = rows.group_by { Ctl::Lineup.week_of(info[_1.match_id]&.played_at || _1.created_at) }.sort.map do |week, list|
        { week: week, counted: list.select(&:counted).sum(&:points), bench: list.reject(&:counted).sum(&:points) }
      end.last(10)
      @roles = Ctl::Lineup::MINIMUM.keys.index_with do |role|
        @analysis.lines.select { _1.player.role == role }.sum(&:total)
      end
    end

    private

    def squad = current_ctl_user.lots.where(status: 'sold').includes(:player).map(&:player)
  end
end
