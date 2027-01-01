module Spl
  # Email and password, or a passkey: the same as the auction league
  class SessionsController < Devise::SessionsController
    layout 'spl_gate'

    protected

    def after_sign_in_path_for(_resource) = spl_dashboard_path
    def after_sign_out_path_for(_resource_or_scope) = new_spl_user_session_path
  end
end
