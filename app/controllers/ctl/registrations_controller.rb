module Ctl
  class RegistrationsController < Devise::RegistrationsController
    layout 'ctl'
    before_action -> { devise_parameter_sanitizer.permit(:sign_up, keys: %i[name team_name photo]) }, only: :create
  end
end
