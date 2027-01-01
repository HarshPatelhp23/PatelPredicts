# The 50-run bonus is now 5 and the separate "Fifty" and "Hundred" lines are gone.
# If the admin had saved the scoring rules before, drop the old values so the new ones apply.
class UpdateCtlBonusRules < ActiveRecord::Migration[7.0]
  def up
    execute "UPDATE ctl_settings SET value = value #- '{points,runs_50}' WHERE key = 'rules' AND (value->'points'->>'runs_50')::numeric = 8"
    execute "UPDATE ctl_settings SET value = value #- '{points,fifty}' #- '{points,hundred}' WHERE key = 'rules'"
  end

  def down; end
end
