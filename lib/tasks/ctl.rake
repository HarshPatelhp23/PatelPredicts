namespace :ctl do
  desc 'Import IPL squads, players and their IPL stats (needs CTL_SERIES_ID; resumable)'
  task import_players: :environment do
    Ctl::Importer.run
  end

  desc 'List recent league series with their ids (1 API call)'
  task series: :environment do
    Ctl::Cricbuzz.get('/series/v1/league')['seriesMapProto'].to_a.each do |group|
      group['series'].to_a.each { puts "#{_1['id']}  #{_1['name']}" }
    end
  end

  desc 'Score completed IPL matches (pass a match id to fetch it again)'
  task :score, [:match_id] => :environment do |_, args|
    puts "Scored #{Ctl::Scorer.run(args[:match_id])} match(es). #{Ctl::Cricbuzz.usage}."
  end

  desc 'Rebuild points from stored scorecards (no API calls)'
  task recalculate: :environment do
    puts "Recalculated #{Ctl::Scorer.recalculate} match(es)"
  end

  desc 'Save one raw scorecard to tmp/ so you can compare it with the app (1 API call)'
  task :probe, [:match_id] => :environment do |_, args|
    abort 'Usage: bin/rails "ctl:probe[MATCH_ID]"' if args[:match_id].blank?
    raw = Ctl::Cricbuzz.get("/mcenter/v1/#{args[:match_id]}/scard", fresh: true)
    file = Rails.root.join("tmp/scorecard_#{args[:match_id]}.json")
    File.write(file, JSON.pretty_generate(raw))
    parsed = Ctl::Scorecard.parse(raw)
    puts "Saved #{file}. Read #{parsed.sum { _1['batting'].size }} batters and #{parsed.sum { _1['bowling'].size }} bowlers."
  end

  desc 'List players that have no photo in app/assets/images'
  task missing_images: :environment do
    missing = Ctl::Player.order(:name).reject { Ctl::State.face(_1.name) }
    missing.each { puts _1.name }
    puts "#{missing.size} without a photo"
  end

  desc 'Make an account the auctioneer: bin/rails "ctl:admin[you@example.com]"'
  task :admin, [:email] => :environment do |_, args|
    user = Ctl::User.find_by!(email: args[:email].to_s.strip.downcase)
    user.update!(role: 'admin')
    puts "#{user.email} is now the admin"
  end
end
