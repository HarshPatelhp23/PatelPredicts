# Dry run of a season. Ctl::Player is never touched.
namespace :ctl do
  run = lambda do |&work|
    work.call
  rescue Ctl::Demo::Error, Ctl::Cricbuzz::Error, Ctl::Cricbuzz::LimitReached => e
    abort e.message
  end

  desc '10 demo teams with squads, week 1 XIs and 3 scored matches. SCORE=0 skips scoring, POOLS=2 for two pools'
  task demo: :environment do
    run.call do
      Ctl::Demo.setup!(ENV['FROM'], pools: ENV.fetch('POOLS', '1').to_i.clamp(1, 5))
      count = ENV.fetch('SCORE', '3').to_i.clamp(0, 80)
      next if count.zero?

      begin
        Ctl::Demo.score!(count)
      rescue StandardError => e # no saved scorecards and no API calls left
        puts "Teams and XIs are ready, but matches could not be scored: #{e.message}"
      end
    end
  end

  desc 'Score the next completed matches for the demo: bin/rails "ctl:demo_score[3]"'
  task :demo_score, [:count] => :environment do |_, args|
    run.call { Ctl::Demo.score!((args[:count] || 3).to_i.clamp(1, 80)) }
  end

  desc 'Show the demo points table'
  task demo_status: :environment do
    Ctl::Demo.status
  end

  desc 'Remove all demo data. Keeps players. RESET_RULES=1 also restores the rulebook points'
  task demo_undo: :environment do
    run.call { Ctl::Demo.undo!(reset_rules: ENV['RESET_RULES'] == '1') }
  end
end
