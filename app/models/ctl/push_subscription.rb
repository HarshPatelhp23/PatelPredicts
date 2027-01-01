module Ctl
  # one row per phone or browser that turned notifications on
  class PushSubscription < ApplicationRecord
    belongs_to :user, class_name: 'Ctl::User', foreign_key: :ctl_user_id
    validates :p256dh, :auth, presence: true
    validate { errors.add(:endpoint, 'is not a known push service') unless Ctl::Push.allowed?(endpoint) }
  end
end
