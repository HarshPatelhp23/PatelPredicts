namespace :spl do
  desc 'Create 30 auction players from the SPL 10 files (unsold, in no team). Run again to refresh everyone\'s ratings'
  task players: :environment do
    result = Spl::SampleSquad.create!
    result[:created].each { |p| puts format('added    %-24s bat %3d  bowl %3d', p.name, p.batting, p.bowling) }
    result[:updated].each do |p, bat, bowl|
      puts format('updated  %-24s bat %3d -> %3d  bowl %3d -> %3d', p.name, bat.to_i, p.batting, bowl.to_i, p.bowling)
    end
    puts "\nAdded #{result[:created].size} players, updated #{result[:updated].size} ratings. #{AuctionPlayer.count} auction players in all."
  end
end
