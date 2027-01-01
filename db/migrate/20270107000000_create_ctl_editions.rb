# Patel Times back issues: each week's paper is saved as it was printed
class CreateCtlEditions < ActiveRecord::Migration[7.0]
  def change
    create_table :ctl_editions do |t|
      t.bigint :pool_id, null: false
      t.date :week, null: false
      t.integer :number, null: false
      t.string :stamp, null: false # changes when the week's points are corrected
      t.jsonb :data, null: false, default: {}
      t.timestamps
    end
    add_index :ctl_editions, [:pool_id, :week], unique: true
  end
end
