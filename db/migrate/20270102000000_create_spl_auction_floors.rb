class CreateSplAuctionFloors < ActiveRecord::Migration[7.0]
  def change
    create_table :spl_auction_floors do |t|
      t.bigint :current_player_id
      t.bigint :passed_ids, array: true, null: false, default: []
      t.timestamps
    end
  end
end
