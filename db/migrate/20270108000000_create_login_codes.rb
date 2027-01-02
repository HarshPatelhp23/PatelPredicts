# One-time codes emailed to people who forgot their password (CTL and SPL).
class CreateLoginCodes < ActiveRecord::Migration[7.0]
  def change
    create_table :login_codes do |t|
      t.string :league, null: false
      t.string :email, null: false
      t.string :digest
      t.datetime :expires_at
      t.datetime :sent_at
      t.datetime :window_started_at
      t.integer :sent_in_window, null: false, default: 0
      t.integer :attempts, null: false, default: 0
      t.timestamps
    end
    add_index :login_codes, %i[league email], unique: true
  end
end
