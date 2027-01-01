namespace :ctl do
  desc 'Load the IPL schedule from db/data/ipl_2026_schedule.csv (or FILE=path.csv). No API calls'
  task schedule: :environment do
    path = ENV['FILE'].presence || Rails.root.join(Ctl::Fixture::FILE)
    puts "#{Ctl::Fixture.load_csv(File.read(path))} matches loaded. #{Ctl::Fixture.count} in the schedule."
  end

  desc 'Save players, SPL auction players, schedule and scorecards to db/data/ctl_data.json'
  task export_data: :environment do
    Ctl::Fixture.load_file if Ctl::Fixture.none?
    data = Ctl::DataTransfer.export
    puts "Saved #{data['players'].size} players, #{data['fixtures'].size} fixtures and #{data['matches'].size} scorecards to #{Ctl::DataTransfer::FILE}"
  end

  desc 'Load db/data/ctl_data.json into this database. Safe to run again'
  task import_data: :environment do
    data = JSON.parse(Rails.root.join(Ctl::DataTransfer::FILE).read)
    puts "Now in this database: #{Ctl::DataTransfer.import(data).map { "#{_2} #{_1}" }.join(', ')}"
  end

  desc 'Copy CTL players, SPL auction players, schedule and scorecards from this computer to production: PROD_DATABASE_URL=... bin/rails ctl:push_data'
  task push_data: :environment do
    url = Rails.application.credentials.fetch(:PROD_DATABASE_URL).presence or abort 'Set PROD_DATABASE_URL to the External Database URL from Render'
    abort 'Run this on your own computer, not in production' if Rails.env.production?

    Ctl::Fixture.load_file if Ctl::Fixture.none?
    data = Ctl::DataTransfer.collect
    abort 'This computer has no players to copy' if data['players'].empty? && data['auction_players'].empty?

    ActiveRecord::Base.establish_connection(url)
    begin
      abort 'Production has no CTL tables yet: deploy and run db:migrate there first' unless ActiveRecord::Base.connection.table_exists?('ctl_fixtures')

      [Ctl::Player, Ctl::Fixture, Ctl::Match, Ctl::Setting, AuctionPlayer, User].each(&:reset_column_information)
      puts "Copying to #{ActiveRecord::Base.connection_db_config.configuration_hash[:host] || 'the production database'} ..."
      puts "Production now has #{Ctl::DataTransfer.import(data).map { "#{_2} #{_1}" }.join(', ')}. No API calls used."
      # optional: make someone who has already signed up on the live site a CTL admin
      if (email = "ppadmin@gmail.com".to_s.strip.downcase).present?
        found = Ctl::User.where(email: email).update_all(role: 'admin', updated_at: Time.current)
        puts found.zero? ? "No account #{email} in production yet: sign up there, then run this again" : "#{email} is now a CTL admin"
      end
    ensure
      ActiveRecord::Base.establish_connection(Rails.env.to_sym)
    end
  end
end
