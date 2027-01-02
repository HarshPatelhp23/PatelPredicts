# frozen_string_literal: true

class ApplicationController < ActionController::Base
  include Pagy::Backend
  protect_from_forgery with: :null_session
  before_action :configure_permitted_parameters, if: :devise_controller?
  # before_action :authenticate_user!, unless: -> { request.path.start_with?('/admin') }

  def after_sign_in_path_for(resource)
    return '/ctl' if resource.is_a?(Ctl::User)
    return '/spl/dashboard' if resource.is_a?(Spl::User)

    resource.instance_of?(User) ? '/after_login' : '/admin'
  end

  # partners act for their team, so team data is always looked up through this
  def current_team = current_ctl_user&.team
  helper_method :current_team

  # Owners see their own pool. The admin can look at any pool and the choice is remembered.
  def current_pool
    return unless current_ctl_user
    return current_team&.pool unless current_ctl_user.admin?
    return @current_pool if @current_pool

    asked = Ctl::Pool.find_by(id: params[:pool]) if params[:pool].present?
    session[:ctl_pool_id] = asked.id if asked
    # an admin who owns a team starts on their own pool
    @current_pool = asked || Ctl::Pool.find_by(id: session[:ctl_pool_id]) || current_team&.pool || Ctl::Pool.order(:id).first
  end
  helper_method :current_pool

  # who can run the SPL player auction: an /admin login, or an SPL player marked as admin
  def spl_auctioneer?
    admin_user_signed_in? || (spl_user_signed_in? && current_spl_user.is_admin?)
  end
  helper_method :spl_auctioneer?

  protected

  def require_pool!
    render 'ctl/shared/no_pool', layout: 'ctl' unless current_pool
  end

  def configure_permitted_parameters
    devise_parameter_sanitizer.permit(:sign_up, keys: %i[name team_name]) if resource_name == :ctl_user
    devise_parameter_sanitizer.permit(:sign_up, keys: %i[email passowrd password_confirmation username])
    devise_parameter_sanitizer.permit(:account_update, keys: %i[email passowrd password_confirmation username])
  end
end
