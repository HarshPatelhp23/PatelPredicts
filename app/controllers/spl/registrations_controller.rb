module Spl
  class RegistrationsController < Devise::RegistrationsController
    layout 'spl_gate'
    before_action -> { devise_parameter_sanitizer.permit(:sign_up, keys: %i[name]) }, only: :create
    before_action -> { devise_parameter_sanitizer.permit(:account_update, keys: %i[name]) }, only: :update

    protected

    def after_sign_up_path_for(_resource) = spl_dashboard_path
    def after_update_path_for(_resource) = spl_dashboard_path
  end
end
