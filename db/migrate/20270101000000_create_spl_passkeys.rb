class CreateSplPasskeys < ActiveRecord::Migration[7.0]
  def change
    create_table :spl_passkeys do |t|
      t.references :spl_user, null: false, foreign_key: true
      t.string :external_id, :public_key, :label, null: false
      t.bigint :sign_count, null: false, default: 0
      t.timestamps
    end
    add_index :spl_passkeys, :external_id, unique: true
  end
end
