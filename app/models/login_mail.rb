require "httparty"

# Sends the sign-in code over HTTPS, because Render's free plan blocks normal mail (SMTP).
# With MAIL_SCRIPT_URL set it goes through the Google Apps Script in docs/mail_relay.gs, so it
# really comes from the league's Gmail. Without it, the app's usual mail setup is used.
class LoginMail
  class Failed < StandardError; end

  def self.deliver(to:, name:, code:, league:)
    subject = "#{code} is your #{league} sign-in code"
    text = "Hi #{name},\n\nYour #{league} sign-in code is #{code}. It works for 10 minutes.\n\n" \
           "If you did not ask for it, ignore this mail. Do not share the code with anyone."
    html = <<~HTML
      <div style="font-family:Arial,sans-serif;max-width:420px">
        <p>Hi #{ERB::Util.html_escape(name)},</p>
        <p>Your #{league} sign-in code is</p>
        <p style="font-size:34px;font-weight:bold;letter-spacing:8px">#{code}</p>
        <p>It works for 10 minutes. If you did not ask for it, ignore this mail. Do not share it with anyone.</p>
      </div>
    HTML

    Rails.logger.info("Sign-in code for #{to}: #{code}") if Rails.env.development?
    ENV['MAIL_SCRIPT_URL'].present? ? by_script(to, subject, text, html) : by_app_mailer(to, subject, text, html)
  rescue Failed
    raise
  rescue StandardError => e
    raise Failed, "#{e.class}: #{e.message}"
  end

  def self.by_script(to, subject, text, html)
    res = HTTParty.post(ENV['MAIL_SCRIPT_URL'], timeout: 20, headers: { 'Content-Type' => 'application/json' },
                        body: { key: ENV['MAIL_SCRIPT_KEY'], to: to, subject: subject, text: text, html: html }.to_json)
    raise Failed, "mail script answered #{res.code}: #{res.body.to_s[0, 120]}" unless res.success? && res.body.to_s.strip == 'ok'
  end

  def self.by_app_mailer(to, subject, text, html)
    mail = ActionMailer::Base.mail(from: ApplicationMailer.default[:from], to: to, subject: subject) do |format|
      format.text { text }
      format.html { html.html_safe }
    end
    mail.deliver_now
  end
end
