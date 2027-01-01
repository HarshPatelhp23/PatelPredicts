module Ctl
  class MyTeamController < ApplicationController
    before_action :authenticate_ctl_user!, except: :join
    before_action :owner_only, only: %i[new_link remove_partner]
    layout 'ctl'
    helper CtlHelper

    def show
      @team = current_team
    end

    def tune
      Ctl::Tune.choose!(current_team, params[:tune])
      Ctl::Pool.where(id: current_team.pool_id).each { Ctl::State.broadcast(_1) }
      redirect_to ctl_my_team_path, notice: "Victory tune set: #{Ctl::Tune::NAMES[Ctl::Tune.of(current_team.id)]}."
    end

    # the short link an owner sends to partners
    def join
      return redirect_to new_ctl_user_registration_path(join: params[:code]) unless ctl_user_signed_in?

      redirect_to ctl_my_team_path, notice: "You are already signed in as #{current_ctl_user.name}. An invite link is for a new partner."
    end

    def new_link
      current_ctl_user.new_invite!
      redirect_to ctl_my_team_path, notice: 'New invite link ready. The old one no longer works.'
    end

    # removes the partner's login; the squad, XI and points stay with the team
    def remove_partner
      partner = current_ctl_user.partners.find(params[:id])
      partner.destroy!
      current_ctl_user.new_invite! # so they cannot walk back in with the old link
      redirect_to ctl_my_team_path, notice: "#{partner.name} no longer has access. Your invite link has changed."
    end

    private

    def owner_only
      head :forbidden unless current_ctl_user.owner?
    end
  end
end
