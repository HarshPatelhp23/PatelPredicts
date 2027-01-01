module Ctl
  # Read-only history of XI submissions
  class LineupLog < ApplicationRecord
    belongs_to :owner, class_name: 'Ctl::User', foreign_key: :ctl_user_id, optional: true

    def readonly? = persisted?
  end
end
