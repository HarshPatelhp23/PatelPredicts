module Ctl
  # The short victory tune each team hears when it wins a player. The notes are in shared/_tunes.
  module Tune
    NAMES = ['Stadium charge', 'Royal entry', 'Dhol party', 'Six over the roof', 'Last-ball thriller',
             'Victory lap', 'Twin trumpets', 'Lucky bells', 'Thunder roll', 'Champion bounce'].freeze

    def self.key(user_id) = "tune:#{user_id}"

    # the team's own choice, else one that differs from its neighbours
    def self.of(user_id, chosen = nil)
      chosen ||= Ctl::Setting.read(key(user_id))['n']
      (chosen || user_id % NAMES.size).to_i.clamp(0, NAMES.size - 1)
    end

    def self.choose!(user, number) = Ctl::Setting.write(key(user.id), 'n' => number.to_i.clamp(0, NAMES.size - 1))
  end
end
