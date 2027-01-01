class CreateCtl < ActiveRecord::Migration[7.0]
  def change
    create_table :ctl_users do |t|
      t.string :name, :team_name, null: false
      t.string :email, :encrypted_password, null: false, default: ''
      t.string :reset_password_token
      t.datetime :reset_password_sent_at, :remember_created_at
      t.boolean :is_admin, null: false, default: false
      t.string :franchise
      t.integer :franchise_price, null: false, default: 0 # lakh
      t.integer :rtm_used, null: false, default: 0
      t.timestamps
    end
    add_index :ctl_users, :email, unique: true
    add_index :ctl_users, :franchise, unique: true

    create_table :ctl_lots do |t|
      t.references :player, null: false, foreign_key: true, index: { unique: true }
      t.references :ctl_user, foreign_key: true
      t.string :status, null: false
      t.integer :price # lakh
      t.boolean :rtm, null: false, default: false
      t.timestamps
    end
    add_index :ctl_lots, :status, unique: true, where: "status = 'live'", name: 'one_live_ctl_lot'
  end
end
