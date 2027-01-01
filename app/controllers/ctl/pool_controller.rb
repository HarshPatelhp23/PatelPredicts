module Ctl
  # Players still to come up in the auction, and players nobody bought
  class PoolController < ApplicationController
    before_action :authenticate_ctl_user!
    layout 'ctl'
    helper CtlHelper
    before_action :require_pool!

    def show
      @view = params[:view] == 'unsold' ? 'unsold' : 'upcoming'
      taken = current_pool.lots.pluck(:player_id, :status)
      unsold = taken.filter_map { |id, status| id if status == 'unsold' }
      groups = { 'upcoming' => Ctl::Player.where.not(id: taken.map(&:first)), 'unsold' => Ctl::Player.where(id: unsold) }
      @counts = groups.transform_values(&:count)

      @teams = Ctl::Player.distinct.pluck(:team_name).sort
      @team = params[:team].presence_in(@teams)
      @role = params[:role].presence_in(Ctl::ROLE_ORDER)
      list = groups[@view]
      list = list.where(team_name: @team) if @team
      list = list.where(role: @role) if @role
      @players = list.to_a.sort_by { [Ctl::ROLE_ORDER.index(_1.role) || 9, _1.name] }.group_by(&:role)

      images = Ctl::PlayerImage.index
      @faces = @players.values.flatten.to_h do |player|
        file = Ctl::PlayerImage.find(player.name, images)
        [player.id, Ctl::State.asset(file || "ipl/#{player.name.parameterize(separator: '_')}.jpg")]
      end
    end
  end
end
