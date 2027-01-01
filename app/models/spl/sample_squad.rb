require 'csv'

module Spl
  # Auction players made from one season's files.
  module SampleSquad
    SEASON = 10
    SIZE = 30
    BASE_PRICE = Spl::AuctionFloor::RESERVE # the money held back for each open spot

    # everyone in that season's batting or bowling file, best rated first
    def self.names(cards)
      found = %w[batting bowling].flat_map do |kind|
        file = Rails.root.join(Spl::Rating::DIR, "spl#{SEASON}_#{kind}.csv")
        CSV.read(file, headers: true, encoding: 'bom|utf-8').map { (_1['PlayerName'] || _1['Player']).to_s.squish }
      end
      found.reject(&:empty?).uniq { Spl::Rating.key(_1) }.sort_by { [-cards.fetch(Spl::Rating.key(_1)).overall, _1] }
    end

    # Safe to run again: everyone already there gets today's ratings, and players are
    # only added until this season has SIZE of them.
    def self.create!
      cards = Spl::Rating.load
      season = names(cards)
      AuctionPlayer.transaction do
        updated = rerate!(cards)
        have = AuctionPlayer.pluck(:name).map { Spl::Rating.key(Spl::Rating.find(cards, _1)&.name || _1) }.to_set
        there, missing = season.partition { have.include?(Spl::Rating.key(_1)) }
        created = missing.first([SIZE - there.size, 0].max).map { add!(cards.fetch(Spl::Rating.key(_1)), _1) }
        Spl::AuctionFloor.ping if updated.any?
        { created: created, updated: updated, there: there.size }
      end
    end

    # Only the rating changes. Sales, captaincy, teams and points stay as they are.
    # Returns [player, old batting, old bowling] for those whose rating moved.
    def self.rerate!(cards)
      AuctionPlayer.order(:name).filter_map do |player|
        card = Spl::Rating.find(cards, player.name)
        next unless card

        before = [player.batting, player.bowling]
        next if before == [card.batting, card.bowling]

        changes = { batting: card.batting, bowling: card.bowling, updated_at: Time.current }
        # a category picked by hand is left alone; one that came from the old rating follows the new one
        changes[:category] = category(card.batting, card.bowling) if player.category == category(before[0].to_i, before[1].to_i)
        player.update_columns(changes)
        [player, *before]
      end
    end

    def self.add!(card, name)
      player = AuctionPlayer.new(name: name, batting: card.batting, bowling: card.bowling, sold: false, base_price: BASE_PRICE,
                                 category: category(card.batting, card.bowling), wickets: card.wickets.to_s, eco: card.economy, points: 0)
      player.note = player.generate_note
      player.save!
      player
    end

    def self.category(batting, bowling)
      return 'legend' if [batting, bowling].min >= 75
      return 'all_rounder' if [batting, bowling].min >= 60
      return 'rising_star' if [batting, bowling].max < 55

      batting >= bowling ? 'power_batter' : 'strike_bowler'
    end
  end
end
