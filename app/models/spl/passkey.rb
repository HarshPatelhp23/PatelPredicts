module Spl
  class Passkey < ApplicationRecord
    self.table_name = 'spl_passkeys'
    belongs_to :user, class_name: 'Spl::User', foreign_key: :spl_user_id
    validates :external_id, :public_key, :label, presence: true
  end
end
