module Ctl
  class Passkey < ApplicationRecord
    belongs_to :user, class_name: 'Ctl::User', foreign_key: :ctl_user_id
    validates :external_id, :public_key, :label, presence: true
  end
end
