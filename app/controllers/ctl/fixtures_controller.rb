module Ctl
  # The week's matches, and how many of each team's players are in them
  class FixturesController < ApplicationController
    protect_from_forgery with: :exception
    before_action :authenticate_ctl_user!
    layout 'ctl'
    helper CtlHelper
    before_action :require_pool!

    def show
      weeks = Ctl::Fixture.order(:starts_at).pluck(:starts_at).map { Ctl::Lineup.week_of(_1) }.uniq
      now = Ctl::Fixture.this_week
      asked = weeks.find { _1.to_s == params[:week] }
      # this week, else the next one with matches, else the last one played
      @week = asked || weeks.find { _1 >= now } || weeks.last || now
      at = weeks.index(@week)
      @previous = weeks[at - 1] if at&.positive?
      @next = weeks[at + 1] if at
      @matches = Ctl::Fixture.in_week(@week)

      xi_week = Ctl::Fixture.lineup_week(@week)
      # another team's XI stays secret until its week starts
      @revealed = xi_week <= Ctl::Lineup.week_of(Time.current)
      mine = current_team&.id
      owners = current_pool.owners.sort_by { [_1.id == mine ? 0 : 1, _1.id] }
      squads = current_pool.lots.where(status: 'sold').includes(:player).group_by(&:ctl_user_id)
      @teams = owners.map do |owner|
        players = squads.fetch(owner.id, []).map(&:player).sort_by { [Ctl::ROLE_ORDER.index(_1.role) || 9, _1.name] }
        show_xi = @revealed || owner.id == mine
        xi = show_xi ? Ctl::Lineup.for_week(owner.id, xi_week)&.player_ids.to_a : []
        { owner: owner, players: players, xi: xi, show_xi: show_xi, mine: owner.id == mine,
          codes: players.index_with { Ctl::Fixture.code_for(_1.team_name) } }
      end
    end
  end
end
