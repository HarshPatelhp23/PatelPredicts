module Ctl
  class SyncPlayersJob < ApplicationJob
    def perform
      Ctl::Cricbuzz.sync_players
      Ctl::State.broadcast_all
    rescue Ctl::Cricbuzz::LimitReached => e
      Rails.logger.warn("CTL sync paused: #{e.message}") # progress is saved; run again tomorrow
    end
  end
end
