# Lets a team owner (or partner) also run the league, without giving up their team.
class AddIsAdminToCtlUsers < ActiveRecord::Migration[7.0]
  def change
    add_column :ctl_users, :is_admin, :boolean, null: false, default: false
  end
end
