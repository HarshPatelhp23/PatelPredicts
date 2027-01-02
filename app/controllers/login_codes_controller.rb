# Forgot your password? Get a code by email, sign in with it, then choose a new password.
class LoginCodesController < ApplicationController
  LEAGUES = {
    'ctl' => { scope: :ctl_user, model: 'Ctl::User', layout: 'ctl', gate: 'ctl/shared/gate', name: 'Patel-Predicts CTL' },
    'spl' => { scope: :spl_user, model: 'Spl::User', layout: 'spl_gate', gate: 'spl/shared/gate', name: 'Sugam Premier League' }
  }.freeze

  layout -> { league[:layout] }
  helper_method :league, :pages
  before_action :require_email, only: %i[verify confirm]
  before_action :require_fresh_sign_in, only: %i[password update_password]

  def new; end

  def create
    email = params[:email].to_s.strip.downcase
    return redirect_to(pages[:new], alert: 'Enter your email address') unless email.include?('@')

    session[key(:email)] = email
    send_code(email)
  end

  def verify; end

  def confirm
    email = session[key(:email)]
    user = model.find_by(email: email)
    unless user && LoginCode.redeem(params[:league], email, params[:code])
      return redirect_to(pages[:verify], alert: 'That code is wrong or has expired. Check the latest mail, or send a new code.')
    end

    session.delete(key(:email))
    sign_in(league[:scope], user)
    session[key(:fresh)] = Time.current.to_i
    redirect_to pages[:password], notice: 'You are signed in. Choose a new password, or skip for now.'
  end

  def password; end

  def update_password
    user = send("current_#{league[:scope]}")
    secret, again = params.values_at(:password, :password_confirmation)
    return redirect_to(pages[:password], alert: 'Type the new password in both boxes') if secret.blank? || again.blank?

    if user.update(password: secret, password_confirmation: again)
      bypass_sign_in(user, scope: league[:scope])
      session.delete(key(:fresh))
      redirect_to after_sign_in_path_for(user), notice: 'Your new password is saved'
    else
      redirect_to pages[:password], alert: user.errors.full_messages.to_sentence
    end
  end

  private

  def send_code(email)
    user = model.find_by(email: email)
    code = user && LoginCode.issue!(params[:league], email)
    LoginMail.deliver(to: email, name: user.name, code: code, league: league[:name]) if code
    # the same answer whether or not the address has an account
    redirect_to pages[:verify], notice: "If #{email} has an account, a code is on its way. Check spam too."
  rescue LoginMail::Failed => e
    Rails.logger.error("Sign-in code not sent: #{e.message}")
    LoginCode.forget_send(params[:league], email)
    redirect_to pages[:new], alert: 'We could not send the mail just now. Try again in a minute.'
  end

  def league = LEAGUES.fetch(params[:league])
  def model = league[:model].constantize
  def key(name) = "#{params[:league]}_code_#{name}"

  def pages
    l = params[:league]
    { new: send("#{l}_code_path"), verify: send("#{l}_code_verify_path"), password: send("#{l}_code_password_path"),
      sign_in: send("new_#{l}_user_session_path") }
  end

  def require_email
    redirect_to pages[:new] unless session[key(:email)]
  end

  # only straight after signing in with a code
  def require_fresh_sign_in
    fresh = send("#{league[:scope]}_signed_in?") && session[key(:fresh)].to_i > 15.minutes.ago.to_i
    redirect_to pages[:new] unless fresh
  end
end
