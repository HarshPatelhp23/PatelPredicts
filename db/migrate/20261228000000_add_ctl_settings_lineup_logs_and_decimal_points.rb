class AddCtlSettingsLineupLogsAndDecimalPoints < ActiveRecord::Migration[7.0]
  def up
    # admin-editable values: scoring rules and the auctioneer on the podium
    create_table :ctl_settings do |t|
      t.string :key, null: false
      t.jsonb :value, null: false, default: {}
      t.timestamps
    end
    add_index :ctl_settings, :key, unique: true

    # append-only record of every XI submission, shown to all owners
    create_table :ctl_lineup_logs do |t|
      t.bigint :ctl_user_id, null: false
      t.date :week_start, null: false
      t.string :action, null: false
      t.integer :player_ids, array: true, null: false, default: []
      t.datetime :created_at, null: false
    end
    add_index :ctl_lineup_logs, %i[week_start ctl_user_id]
    execute <<~SQL
      INSERT INTO ctl_lineup_logs (ctl_user_id, week_start, action, player_ids, created_at)
      SELECT ctl_user_id, week_start, 'submitted', player_ids, created_at FROM ctl_lineups
    SQL

    # rules such as 0.5 points a run need decimals
    change_column :ctl_match_points, :points, :decimal, precision: 10, scale: 2
  end

  def down = raise(ActiveRecord::IrreversibleMigration)
end
