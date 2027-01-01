# Team names used to be written in the code. This copies them to the captain accounts once,
# so nothing changes on screen; from now on they are edited in /admin, Users.
class BackfillSplTeamNames < ActiveRecord::Migration[7.0]
  NAMES = { 'Yash Agrawal' => 'Shakuni Sena', 'Haardam Doshi' => 'Strikers',
            'Rushabh Shah' => 'Snipers', 'Rushil Khatri' => 'Stallions',
            'Parth Gandhi' => 'Scorchers', 'Harsh' => 'Spartans', 'Sagar Thakkar' => 'Smashers' }.freeze

  def up
    NAMES.each do |captain, team|
      execute "UPDATE users SET franchise_name = #{quote(team)} WHERE username = #{quote(captain)} AND COALESCE(franchise_name, '') = ''"
    end
  end

  def down; end
end
