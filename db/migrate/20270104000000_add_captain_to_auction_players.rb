class AddCaptainToAuctionPlayers < ActiveRecord::Migration[7.0]
  def change
    add_column :auction_players, :captain, :boolean, default: false, null: false
  end
end
