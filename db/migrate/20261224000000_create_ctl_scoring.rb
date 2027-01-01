class CreateCtlScoring < ActiveRecord::Migration[7.0]
  def change
    create_table :ctl_lineups do |t|
      t.references :ctl_user, null: false, foreign_key: true
      t.integer :player_ids, array: true, null: false
      t.datetime :created_at, null: false
    end
    create_table :ctl_match_points do |t|
      t.references :ctl_user, null: false, foreign_key: true
      t.references :player, foreign_key: true # null = franchise win
      t.string :match_id, :title, null: false
      t.integer :points, null: false
      t.datetime :created_at, null: false
    end
    add_index :ctl_match_points, :match_id
  end
end
