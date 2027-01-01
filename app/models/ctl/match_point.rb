module Ctl
  class MatchPoint < ApplicationRecord
    belongs_to :player, class_name: 'Ctl::Player', optional: true

    def title_key = [match_id, title]
  end
end
