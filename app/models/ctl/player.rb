module Ctl
  class Player < ApplicationRecord
    validates :name, :team_name, :role, :cricbuzz_player_id, presence: true
  end
end
