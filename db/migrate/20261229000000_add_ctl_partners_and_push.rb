class AddCtlPartnersAndPush < ActiveRecord::Migration[7.0]
  def change
    # partners log in with their own email and share the team of this owner
    add_column :ctl_users, :team_id, :bigint
    add_index :ctl_users, :team_id

    # which person (or the admin) made each XI change
    add_column :ctl_lineup_logs, :actor, :string

    create_table :ctl_push_subscriptions do |t|
      t.bigint :ctl_user_id, null: false
      t.string :endpoint, :p256dh, :auth, null: false
      t.timestamps
    end
    add_index :ctl_push_subscriptions, :endpoint, unique: true
    add_index :ctl_push_subscriptions, :ctl_user_id
  end
end
