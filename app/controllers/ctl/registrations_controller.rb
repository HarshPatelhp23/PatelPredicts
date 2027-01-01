module Ctl
  class RegistrationsController < Devise::RegistrationsController
    layout 'ctl'
    before_action -> { devise_parameter_sanitizer.permit(:sign_up, keys: %i[name team_name photo team_code]) }, only: :create

    protected

    def after_sign_up_path_for(user) = user.partner? ? ctl_my_team_path(welcome: 1) : super
  end
end
