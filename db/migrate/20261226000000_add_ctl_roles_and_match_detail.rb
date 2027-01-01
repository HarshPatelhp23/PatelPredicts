class AddCtlRolesAndMatchDetail < ActiveRecord::Migration[7.0]
  def up
    add_column :ctl_users, :role, :string, null: false, default: 'owner'
    execute "UPDATE ctl_users SET role = 'admin' WHERE is_admin"
    remove_column :ctl_users, :is_admin

    add_column :ctl_players, :stats_synced_at, :datetime

    # one row per scored IPL match; the card is kept so points can be rebuilt without API calls
    create_table :ctl_matches do |t|
      t.string :match_id, :title, null: false
      t.string :result
      t.datetime :played_at, null: false
      t.jsonb :card, null: false, default: {}
      t.timestamps
    end
    add_index :ctl_matches, :match_id, unique: true

    add_column :ctl_match_points, :stats, :jsonb, null: false, default: {}
    add_column :ctl_match_points, :breakdown, :jsonb, null: false, default: []
    add_column :ctl_match_points, :counted, :boolean, null: false, default: true
  end

  def down = raise(ActiveRecord::IrreversibleMigration)
end
