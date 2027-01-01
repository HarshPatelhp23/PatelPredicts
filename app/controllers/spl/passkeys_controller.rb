module Spl
  # Fingerprint or Face ID sign-in for SPL players, the same way the auction league does it
  class PasskeysController < ApplicationController
    protect_from_forgery with: :exception
    before_action :authenticate_spl_user!, only: %i[options create destroy]

    def options
      user = current_spl_user
      opts = relying_party.options_for_registration(
        user: { id: Base64.urlsafe_encode64("spl-#{user.id}", padding: false), name: user.email, display_name: user.name },
        exclude: Spl::Passkey.where(spl_user_id: user.id).pluck(:external_id),
        authenticator_selection: { resident_key: 'required', user_verification: 'required' }
      )
      session[:spl_passkey_new] = opts.challenge
      render json: opts
    end

    def create
      cred = relying_party.verify_registration(credential_params, session.delete(:spl_passkey_new), user_verification: true)
      Spl::Passkey.create!(spl_user_id: current_spl_user.id, external_id: cred.id, public_key: cred.public_key,
                           sign_count: cred.sign_count, label: params[:label].presence || 'My device')
      head :created
    rescue WebAuthn::Error, ActiveRecord::ActiveRecordError => e
      render json: { error: "Could not save the passkey (#{e.class.name.demodulize})" }, status: :unprocessable_entity
    end

    def destroy
      Spl::Passkey.where(spl_user_id: current_spl_user.id).find(params[:id]).destroy!
      redirect_to edit_spl_user_registration_path, notice: 'Passkey removed'
    end

    def challenge
      opts = relying_party.options_for_authentication(user_verification: 'required')
      session[:spl_passkey_login] = opts.challenge
      render json: opts
    end

    def login
      challenge = session.delete(:spl_passkey_login)
      return render(json: { error: 'Try again' }, status: :unprocessable_entity) unless challenge

      cred, stored = relying_party.verify_authentication(credential_params, challenge, user_verification: true) do |seen|
        Spl::Passkey.find_by!(external_id: seen.id)
      end
      stored.update!(sign_count: cred.sign_count)
      sign_in(:spl_user, stored.user)
      render json: { to: spl_dashboard_path }
    rescue WebAuthn::Error, ActiveRecord::RecordNotFound
      render json: { error: 'That passkey did not work. Sign in with your password.' }, status: :unprocessable_entity
    end

    private

    def relying_party = WebAuthn::RelyingParty.new(origin: request.base_url, name: 'Patel-Predicts')
    def credential_params = params.require(:credential).to_unsafe_h
  end
end
