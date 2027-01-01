# Lets an owner cancel an old partner invite link and get a new one.
class AddCtlInviteVersion < ActiveRecord::Migration[7.0]
  def change
    add_column :ctl_users, :invite_version, :integer, null: false, default: 0
  end
end
