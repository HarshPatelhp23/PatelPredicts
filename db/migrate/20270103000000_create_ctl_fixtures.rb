class CreateCtlFixtures < ActiveRecord::Migration[7.0]
  def change
    create_table :ctl_fixtures do |t|
      t.integer :number, null: false
      t.datetime :starts_at, null: false
      t.string :home, :away, null: false # franchise codes
      t.string :venue, :city
      t.timestamps
    end
    add_index :ctl_fixtures, :number, unique: true
  end
end
