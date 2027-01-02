module Ctl
  # Team logos that ship with the app. Render's free disk is wiped on every restart, so uploads do not last.
  # Put one picture per team in app/assets/images/ctl_logs (ctl_logos works too), named after the team
  # or after anyone in it: "Royal Strikers" is found as royalstrikers.png, royal_strikers.jpg and so on.
  module TeamLogo
    FOLDERS = %w[ctl_logs ctl_logos].freeze
    IMAGES = 'app/assets/images'.freeze

    def self.key(text) = text.to_s.downcase.gsub(/[^\p{Alnum}]/, '')

    # "ctl_logs/royal_strikers.png", or nil
    def self.file(team)
      files = FOLDERS.flat_map do |folder|
        dir = Rails.root.join(IMAGES, folder)
        dir.directory? ? dir.children.select(&:file?).map { "#{folder}/#{_1.basename}" }.sort : []
      end
      files = files.grep(/\.(png|jpe?g|webp|svg)\z/i).index_by { key(File.basename(_1, '.*')) }
      return if files.empty?

      [team.team_name, *team.members.map(&:name)].lazy.filter_map { files[key(_1)] }.first
    end

    # what the pages show: the file from the repository first, then the photo uploaded at sign-up
    def self.url(team)
      return unless team

      found = file(team)
      return ActionController::Base.helpers.asset_path(found) if found

      Rails.application.routes.url_helpers.rails_blob_path(team.photo, only_path: true) if team.photo.attached?
    end

    def self.any?(team) = team.photo.attached? || !file(team).nil?
  end
end
