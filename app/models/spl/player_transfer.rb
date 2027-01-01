module Spl
  # Copies SPL auction players between databases, matched by name. Safe to run again:
  # it never touches who has been sold, and never deletes anyone.
  module PlayerTransfer
    # the live auction's own facts stay as they are in the database being copied to
    KEEP = %w[id sold created_at updated_at].freeze

    def self.collect
      teams = ::User.respond_to?(:column_names) && ::User.column_names.include?('franchise_name')
      AuctionPlayer.order(:id).map do |player|
        row = player.attributes.except(*KEEP)
        # a captain's team name is kept on their login, so it travels with the player
        row['franchise_name'] = ::User.all.to_a.find { Spl::Team.same_person?(_1.username, player.name) }&.franchise_name if teams && player.captain?
        row
      end
    end

    # returns how many auction players the database has afterwards
    def self.import(rows)
      existing = AuctionPlayer.all.to_a.index_by { Spl::Rating.key(_1.name) }
      rows.each do |row|
        team = row['franchise_name']
        player = existing[Spl::Rating.key(row['name'])] || AuctionPlayer.new(sold: false)
        player.assign_attributes(row.slice(*AuctionPlayer.column_names).except(*KEEP))
        # never a sixth captain: the player is still copied, just not as captain
        player.captain = false if player.captain? && player.will_save_change_to_captain? && AuctionPlayer.captains.where.not(id: player.id).count >= AuctionPlayer::MAX_CAPTAINS
        player.save!
        next if team.blank? || !player.captain?

        account = ::User.all.to_a.find { Spl::Team.same_person?(_1.username, player.name) }
        account.update_columns(franchise_name: team) if account && account.franchise_name.blank?
      end
      AuctionPlayer.count
    end
  end
end
