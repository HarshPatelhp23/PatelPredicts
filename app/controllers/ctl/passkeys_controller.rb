module Ctl
  # Fingerprint / Face ID sign-in (WebAuthn). The private key never leaves the person's device.
  class PasskeysController < ApplicationController
    protect_from_forgery with: :exception
    before_action :authenticate_ctl_user!, only: %i[index options create destroy]
    layout 'ctl'

    def index
      @passkeys = Ctl::Passkey.where(ctl_user_id: current_ctl_user.id).order(:created_at)
    end

    def options
      user = current_ctl_user
      opts = relying_party.options_for_registration(
        user: { id: Base64.urlsafe_encode64("ctl-#{user.id}", padding: false), name: user.email, display_name: user.name },
        exclude: Ctl::Passkey.where(ctl_user_id: user.id).pluck(:external_id),
        authenticator_selection: { resident_key: 'required', user_verification: 'required' }
      )
      session[:ctl_passkey_new] = opts.challenge
      render json: opts
    end

    def create
      cred = relying_party.verify_registration(credential_params, session.delete(:ctl_passkey_new), user_verification: true)
      Ctl::Passkey.create!(ctl_user_id: current_ctl_user.id, external_id: cred.id, public_key: cred.public_key,
                           sign_count: cred.sign_count, label: params[:label].presence || 'My device')
      head :created
    rescue WebAuthn::Error, ActiveRecord::ActiveRecordError => e
      render json: { error: "Could not save the passkey (#{e.class.name.demodulize})" }, status: :unprocessable_entity
    end

    def destroy
      Ctl::Passkey.where(ctl_user_id: current_ctl_user.id).find(params[:id]).destroy!
      redirect_to ctl_passkeys_path, notice: 'Passkey removed'
    end

    def challenge
      opts = relying_party.options_for_authentication(user_verification: 'required')
      session[:ctl_passkey_login] = opts.challenge
      render json: opts
    end

    def login
      challenge = session.delete(:ctl_passkey_login)
      return render(json: { error: 'Try again' }, status: :unprocessable_entity) unless challenge

      cred, stored = relying_party.verify_authentication(credential_params, challenge, user_verification: true) do |seen|
        Ctl::Passkey.find_by!(external_id: seen.id)
      end
      stored.update!(sign_count: cred.sign_count)
      sign_in(:ctl_user, stored.user)
      render json: { to: ctl_root_path }
    rescue WebAuthn::Error, ActiveRecord::RecordNotFound
      render json: { error: 'That passkey did not work. Sign in with your password.' }, status: :unprocessable_entity
    end

    private

    # built per request so it follows whatever ngrok address is in use
    def relying_party = WebAuthn::RelyingParty.new(origin: request.base_url, name: 'Patel-Predicts')

    def credential_params = params.require(:credential).to_unsafe_h
  end
end
