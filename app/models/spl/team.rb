module Spl
  # A captain's side. Captains, team names and logos all come from /admin.
  module Team
    IMAGES = %w[png jpg jpeg webp svg].freeze

    def self.name(user)
      (user.respond_to?(:franchise_name) && user.franchise_name.presence) || "#{user.username}’s XI"
    end

    # the logo uploaded in /admin, else app/assets/images/v_sugam_<team name>.*, else nil
    def self.logo_url(user)
      if user.respond_to?(:team_logo) && user.team_logo.attached?
        return Rails.application.routes.url_helpers.rails_blob_path(user.team_logo, only_path: true)
      end

      base = "v_sugam_#{name(user).parameterize(separator: '_')}"
      ext = IMAGES.find { Rails.root.join("app/assets/images/#{base}.#{_1}").exist? }
      ext && ActionController::Base.helpers.asset_path("#{base}.#{ext}")
    rescue StandardError => e # a missing picture must never take the auction table down
      Rails.logger.warn("No logo for #{user.username}: #{e.message}")
      nil
    end

    def self.same_person?(one, other) = Spl::Rating.key(one) == Spl::Rating.key(other)

    # the captain's own record among the auction players, if there is one
    def self.captain_record(user, players) = players.find { same_person?(_1.name, user.username) }

    # Marking an auction player as captain gives them a team on the auction table
    def self.sync_captain!(player)
      account = ::User.all.to_a.find { same_person?(_1.username, player.name) }
      return account&.update_columns(captain: false) unless player.captain?
      return account.update_columns(captain: true) if account

      password = SecureRandom.base58(24)
      ::User.create!(username: player.name, email: "#{player.name.parameterize}-#{player.id}@captain.spl",
                   password: password, password_confirmation: password, captain: true)
    end
  end
end
