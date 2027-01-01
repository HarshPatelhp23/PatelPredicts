namespace :spl do
  desc 'Rate auction players from lib/spl_data season files. DRY=1 only shows the ratings'
  task rate: :environment do
    done = Spl::Rating.apply!(save: ENV['DRY'] != '1')
    abort 'No season files found in lib/spl_data' if done[:cards].empty?

    puts format('%-24s %4s %4s %4s  %6s %5s %7s %5s', 'Player', 'Bat', 'Bowl', 'All', 'Sixes', 'SR', 'Wickets', 'Econ')
    done[:rated].sort_by { -_2.overall }.each do |player, c|
      puts format('%-24s %4d %4d %4d  %6d %5s %7d %5s', player.name, c.batting, c.bowling, c.overall, c.sixes, c.strike_rate || '-', c.wickets, c.economy || '-')
    end
    puts "\nNot in any season file, left as they were: #{done[:unknown].join(', ')}" if done[:unknown].any?
    puts ENV['DRY'] == '1' ? 'Nothing was saved (DRY=1).' : "Saved #{done[:rated].size} players."
  end
end
