class CreateCtlPlayers < ActiveRecord::Migration[7.0]
  TABLES = %i[ctl_lots ctl_match_points].freeze

  def up
    create_table :ctl_players do |t|
      t.integer :cricbuzz_player_id, null: false
      t.string :name, :team_name, :role, null: false
      t.boolean :foreigner, null: false, default: false
      t.jsonb :stats, null: false, default: {}
      t.timestamps
    end
    add_index :ctl_players, :cricbuzz_player_id, unique: true
    # old rows point at the shared players table, so CTL test data is cleared
    %w[ctl_match_points ctl_lineups ctl_lots].each { execute "DELETE FROM #{_1}" }
    execute 'UPDATE ctl_users SET rtm_used = 0'
    TABLES.each do |t|
      remove_foreign_key t, :players
      add_foreign_key t, :ctl_players, column: :player_id
    end
  end

  def down = raise(ActiveRecord::IrreversibleMigration)
end
