# Pools: each group of up to 10 teams runs its own auction. Everything that exists moves into "Pool 1".
class AddCtlPools < ActiveRecord::Migration[7.0]
  def up
    create_table :ctl_pools do |t|
      t.string :name, null: false
      t.timestamps
    end
    add_index :ctl_pools, 'lower(name)', unique: true, name: 'ctl_pools_name'

    add_reference :ctl_users, :pool, foreign_key: { to_table: :ctl_pools }
    add_reference :ctl_lots, :pool, foreign_key: { to_table: :ctl_pools }

    execute "INSERT INTO ctl_pools (name, created_at, updated_at) VALUES ('Pool 1', NOW(), NOW())"
    execute "UPDATE ctl_users SET pool_id = (SELECT id FROM ctl_pools LIMIT 1) WHERE role = 'owner'"
    execute 'UPDATE ctl_lots SET pool_id = (SELECT id FROM ctl_pools LIMIT 1)'
    execute "UPDATE ctl_settings SET key = 'auctioneer:' || (SELECT id FROM ctl_pools LIMIT 1) WHERE key = 'auctioneer'"
    change_column_null :ctl_lots, :pool_id, false

    # a player, a live lot and a franchise are now unique inside a pool, not across the whole app
    remove_index :ctl_lots, :player_id
    add_index :ctl_lots, :player_id
    add_index :ctl_lots, %i[pool_id player_id], unique: true
    remove_index :ctl_lots, name: 'one_live_ctl_lot'
    add_index :ctl_lots, :pool_id, unique: true, where: "status = 'live'", name: 'one_live_ctl_lot'
    remove_index :ctl_users, :franchise
    add_index :ctl_users, %i[pool_id franchise], unique: true
  end

  def down = raise(ActiveRecord::IrreversibleMigration)
end
