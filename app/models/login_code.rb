# A 6 digit code, good for 10 minutes and 5 tries. Only a keyed hash of it is stored.
class LoginCode < ApplicationRecord
  LIFE = 10.minutes
  TRIES = 5
  GAP = 1.minute       # between two mails to one address
  HOURLY = 5           # mails to one address in an hour; Gmail allows only 100 a day in all

  # Returns the new code, or nil when this address has been mailed too recently or too often.
  def self.issue!(league, email)
    row = find_or_initialize_by(league: league, email: email)
    row.with_lock_if_saved do
      now = Time.current
      row.assign_attributes(window_started_at: now, sent_in_window: 0) unless row.window_started_at&.after?(1.hour.ago)
      next nil if row.sent_at&.after?(GAP.ago) || row.sent_in_window >= HOURLY

      code = format('%06d', SecureRandom.random_number(1_000_000))
      row.update!(digest: sign(code), expires_at: now + LIFE, sent_at: now, sent_in_window: row.sent_in_window + 1, attempts: 0)
      code
    end
  end

  # true once for the right code; the code cannot be used again
  def self.redeem(league, email, code)
    row = find_by(league: league, email: email)
    return false unless row

    row.with_lock do
      next false if row.digest.blank? || row.expires_at.past? || row.attempts >= TRIES

      row.attempts += 1
      right = ActiveSupport::SecurityUtils.secure_compare(row.digest, sign(code.to_s.delete('^0-9')))
      row.digest = nil if right
      row.save!
      right
    end
  end

  # the mail could not be sent, so let the person ask again straight away
  def self.forget_send(league, email) = where(league: league, email: email).update_all(sent_at: nil, digest: nil)

  def self.sign(code) = OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, "login-code-#{code}")

  def with_lock_if_saved(&block) = persisted? ? with_lock(&block) : block.call
end
