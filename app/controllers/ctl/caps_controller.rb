module Ctl
  class CapsController < ApplicationController
    before_action :authenticate_ctl_user!
    layout 'ctl'
    helper CtlHelper

    def show
      @by = params[:by] == 'owners' ? 'owners' : 'players'
      if @by == 'players'
        rows = Ctl::Caps.players(Ctl::Match.pluck(:card))
        @orange = Ctl::Caps.orange(rows)
        @purple = Ctl::Caps.purple(rows)
        @owner_of = Ctl::Lot.where(status: 'sold').includes(:player, :owner).to_h { [_1.player.cricbuzz_player_id, _1.owner.team_name] }
      else
        # owner totals count only runs and wickets from their submitted XIs
        sums = Hash.new { |h, k| h[k] = [0, 0] }
        Ctl::MatchPoint.where(counted: true).where.not(player_id: nil).pluck(:ctl_user_id, :stats).each do |id, stats|
          sums[id][0] += stats.dig('batting', 'runs').to_i
          sums[id][1] += stats.dig('bowling', 'wickets').to_i
        end
        owners = Ctl::User.owners.to_a
        @orange = owners.map { [_1, sums[_1.id][0]] }.sort_by { -_1.last }
        @purple = owners.map { [_1, sums[_1.id][1]] }.sort_by { -_1.last }
      end
    end
  end
end
