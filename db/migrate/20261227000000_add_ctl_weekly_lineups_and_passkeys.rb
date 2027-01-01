class AddCtlWeeklyLineupsAndPasskeys < ActiveRecord::Migration[7.0]
  def up
    add_column :ctl_lineups, :week_start, :date
    # an XI already submitted counts from the week after it was sent
    execute "UPDATE ctl_lineups SET week_start = (date_trunc('week', created_at + interval '5 hours 30 minutes') + interval '7 days')::date"
    execute 'DELETE FROM ctl_lineups a USING ctl_lineups b WHERE a.ctl_user_id = b.ctl_user_id AND a.week_start = b.week_start AND a.id < b.id'
    change_column_null :ctl_lineups, :week_start, false
    add_index :ctl_lineups, %i[ctl_user_id week_start], unique: true

    create_table :ctl_passkeys do |t|
      t.references :ctl_user, null: false, foreign_key: true
      t.string :external_id, :public_key, :label, null: false
      t.bigint :sign_count, null: false, default: 0
      t.timestamps
    end
    add_index :ctl_passkeys, :external_id, unique: true
  end

  def down = raise(ActiveRecord::IrreversibleMigration)
end
