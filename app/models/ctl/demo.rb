module Ctl
  # Test data for a dry run of a whole season on completed matches. See lib/tasks/ctl_demo.rake.
  # It never creates, changes or deletes Ctl::Player: those cost API calls to import.
  module Demo
    class Error < StandardError; end

    DOMAIN = '@demo.test'.freeze
    PASSWORD = 'demo1234'.freeze
    TEAMS = ['Patel Panthers', 'Surat Strikers', 'Nadiad Ninjas', 'Anand Avengers', 'Baroda Blasters',
             'Rajkot Royals', 'Kutch Kings', 'Vapi Vipers', 'Bhavnagar Bulls', 'Mehsana Mavericks'].freeze
    QUOTA = { 'wicket_keeper' => 2, 'batsman' => 6, 'all_rounder' => 4, 'bowler' => 7 }.freeze # 19 players
    PRICES = [900, 800, 700, 600, 500, 400, 350, 300, 250, 200, 150, 120, 100, 80, 60, 50, 40, 30, 20].freeze
    MAX_DEMO_OVERSEAS = 6
    PHOTO = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg=='.freeze

    def self.users = Ctl::User.where('email LIKE ?', "%#{DOMAIN}")
    def self.real_teams? = Ctl::User.owners.where.not('email LIKE ?', "%#{DOMAIN}").exists?
    def self.backup = Rails.root.join('tmp/ctl_demo_matches.json')

    # the date of the season's first match, from the schedule (db/data/ipl_2026_schedule.csv)
    def self.opening_day
      Ctl::Fixture.load_file if Ctl::Fixture.none?
      Ctl::Fixture.order(:starts_at).first.local.to_date
    end

    # first_match: overrides the schedule's first date
    def self.setup!(first_match = nil, out = $stdout, pools: 1)
      raise Error, 'Real teams already exist, so the demo will not run over them' if real_teams?
      raise Error, 'The demo is already set up. Run: bin/rails ctl:demo_undo' if users.exists?
      raise Error, 'Clear the existing auction first (there are players already sold)' if Ctl::Lot.where(status: 'sold').exists?

      opening = first_match.present? ? Date.parse(first_match.to_s) : opening_day
      week = opening.beginning_of_week(:monday)
      # how often each franchise plays in that week, so the XIs favour players who actually play
      games = Ctl::Fixture.in_week(week).flat_map { [_1.home, _1.away] }.tally
      test_date = Ctl::Setting.read('schedule')['today']
      Ctl::Lot.transaction do
        Ctl::Lot.delete_all
        have = Ctl::Pool.order(:id).to_a
        made = (have.size...pools).map { |i| Ctl::Pool.create!(name: "Demo Pool #{i + 1}") }
        list = (have + made).first(pools)
        Ctl::Setting.write('demo', 'matches' => Ctl::Match.pluck(:match_id), 'pools' => made.map(&:id), 'test_date' => test_date)
        # the app shows the schedule as if today were the opening day; demo_undo puts it back
        Ctl::Setting.write('schedule', 'today' => opening.iso8601)
        Ctl::User.find_by(role: 'admin') || Ctl::User.create!(name: 'Demo Admin', team_name: 'Organiser', email: "admin#{DOMAIN}", password: PASSWORD, role: 'admin')

        # every pool drafts from the full player list; the order is reversed in every other pool so teams differ
        list.each_with_index do |pool, p|
          squads = p.odd? ? draft.reverse : draft
          teams = TEAMS.each_with_index.map { |name, i| create_owner(p.zero? ? name : "#{name} #{p + 1}", p * TEAMS.size + i, pool) }
          if p.zero?
            %w[a b].each do |letter|
              Ctl::User.create!(name: "Partner #{letter.upcase}", team_name: teams.first.team_name, email: "owner1#{letter}#{DOMAIN}",
                                password: PASSWORD, role: 'partner', team_id: teams.first.id)
            end
          end

          out.puts "#{pool.name}:"
          teams.zip(squads).each do |team, squad|
            squad.each_with_index { |player, i| Ctl::Lot.create!(player: player, owner: team, status: 'sold', price: PRICES[i]) }
            Ctl::Lineup.create!(ctl_user_id: team.id, week_start: week, player_ids: eleven(squad.sort_by.with_index { |player, i| [-games.fetch(Ctl::Fixture.code_for(player.team_name), 0), i] }).map(&:id),
                                created_at: week.in_time_zone(Ctl::Lineup::ZONE) - 4.hours, actor: 'Demo')
            out.puts format('  %-22s %2d players, %d overseas, %s left  %s', team.team_name, squad.size, squad.count(&:foreigner), Ctl::Squad.crore(team.remaining), team.email)
          end
        end
      end
      out.puts "Playing XI submitted for all #{pools * TEAMS.size} teams for week 1: #{week.strftime('%-d %b')} to #{(week + 6).strftime('%-d %b %Y')}."
      out.puts "Sign in: owner1#{DOMAIN} to owner#{pools * TEAMS.size}#{DOMAIN} (partners owner1a, owner1b), password #{PASSWORD}"
      out.puts "Admin: #{Ctl::User.find_by(role: 'admin').email}"
    end

    def self.create_owner(name, i, pool)
      team = Ctl::User.new(name: "Demo Owner #{i + 1}", team_name: name, email: "owner#{i + 1}#{DOMAIN}", password: PASSWORD,
                           pool: pool, franchise: Ctl::FRANCHISES.keys[i % TEAMS.size], franchise_price: 500)
      mark = Rails.root.join('app/assets/images/pp_mark.png')
      data = mark.file? ? mark.binread : Base64.decode64(PHOTO)
      team.photo.attach(io: StringIO.new(data), filename: 'demo.png', content_type: 'image/png')
      team.save!
      team
    end

    # snake draft, most experienced players first
    def self.draft
      pool = Ctl::Player.all.to_a.sort_by { [-_1.stats.to_h['Matches'].to_i, _1.id] }
      squads = Array.new(TEAMS.size) { [] }
      take = lambda do |squad, &wanted|
        player = pool.find { |p| wanted.(p) && !(p.foreigner && squad.count(&:foreigner) >= MAX_DEMO_OVERSEAS) }
        squad << pool.delete(player) if player
      end
      QUOTA.each do |role, count|
        count.times do |round|
          (round.even? ? squads : squads.reverse).each { |s| take.(s) { _1.role == role } }
        end
      end
      squads.each { |s| take.(s) { true } while s.size < Ctl::SQUAD_MIN && pool.any? { !_1.foreigner || s.count(&:foreigner) < MAX_DEMO_OVERSEAS } }
      if squads.any? { _1.size < Ctl::SQUAD_MIN }
        raise Error, "Not enough players for 10 squads of #{Ctl::SQUAD_MIN}. Import players first: bin/rails ctl:import_players"
      end

      squads
    end

    def self.eleven(squad)
      xi = []
      add = lambda do |player|
        next if xi.size == 11 || xi.include?(player) || (player.foreigner && xi.count(&:foreigner) >= Ctl::Lineup::MAX_OVERSEAS)

        xi << player
      end
      Ctl::Lineup::MINIMUM.each do |role, min|
        squad.each { |p| add.(p) if p.role == role && xi.count { _1.role == role } < min }
      end
      squad.each { add.(_1) }
      xi
    end

    # Scores the next matches for the demo. Scorecards already on this computer are used first,
    # so API calls are spent only when there are none left.
    def self.score!(count, out = $stdout)
      raise Error, 'Set up the demo first: bin/rails ctl:demo' unless users.exists?

      scored = Ctl::MatchPoint.where(ctl_user_id: users.select(:id)).distinct.pluck(:match_id)
      added = 0
      Ctl::Match.where.not(match_id: scored).order(:played_at).first(count).each do |match|
        Ctl::Scorer.award(match)
        Ctl::Scorer.announce(match)
        out.puts "#{match.title}: scored from the saved scorecard (no API call)"
        added += 1
      end

      done = Ctl::Match.pluck(:match_id)
      stored_matches.reject { done.include?(_1['match_id']) }.sort_by { Time.iso8601(_1['played_at']) }.first(count - added).each do |row|
        match = Ctl::Match.create!(row.slice('match_id', 'title', 'result', 'card').merge('played_at' => Time.iso8601(row['played_at'])))
        Ctl::Scorer.award(match)
        Ctl::Scorer.announce(match)
        out.puts "#{match.title}: restored from the saved copy (no API call)"
        added += 1
      end
      if added < count
        done = Ctl::Match.pluck(:match_id)
        list = Ctl::Scorer.fixtures.select { _1['state'] == 'Complete' && !done.include?(_1['matchId'].to_s) }
        list.sort_by { _1['startDate'].to_i }.first(count - added).each do |info|
          next unless Ctl::Scorer.fetch(info)

          added += 1
          out.puts "#{info.dig('team1', 'teamSName')} v #{info.dig('team2', 'teamSName')}: scored"
        end
      end
      usage = begin
        Ctl::Cricbuzz.usage
      rescue StandardError # the API counter lives in Redis; scoring does not depend on it
        nil
      end
      out.puts ["#{added} match(es) added.", usage].compact.join(' ')
      status(out)
    end

    def self.status(out = $stdout)
      totals = Ctl::MatchPoint.where(counted: true).group(:ctl_user_id).sum(:points)
      Ctl::Pool.order(:id).each do |pool|
        teams = pool.owners.sort_by { -totals.fetch(_1.id, 0) }
        next if teams.empty?

        out.puts "#{pool.name}:"
        teams.each_with_index { |team, i| out.puts format('%2d. %-22s %8s points', i + 1, team.team_name, Ctl::Rules.tidy(totals.fetch(team.id, 0))) }
      end
    end

    def self.stored_matches = backup.file? ? JSON.parse(backup.read) : []

    def self.keep(matches)
      return if matches.empty?

      rows = stored_matches.index_by { _1['match_id'] }
      matches.each do |m|
        rows[m.match_id] = { 'match_id' => m.match_id, 'title' => m.title, 'result' => m.result, 'played_at' => m.played_at.iso8601, 'card' => m.card }
      end
      FileUtils.mkdir_p(backup.dirname)
      backup.write(rows.values.to_json)
    end

    def self.undo!(reset_rules: false, out: $stdout)
      ids = users.pluck(:id)
      raise Error, 'There is no demo data to remove' if ids.empty?

      real = real_teams?
      before = Ctl::Setting.read('demo')['matches'].to_a
      made = Ctl::Setting.read('demo')['pools'].to_a
      removed = real ? [] : Ctl::Match.where.not(match_id: before).to_a
      keep(removed)
      Ctl::Lot.transaction do
        Ctl::MatchPoint.where(match_id: removed.map(&:match_id)).delete_all
        Ctl::Match.where(id: removed.map(&:id)).delete_all
        Ctl::Edition.delete_all unless real
        (real ? Ctl::Lot.where(ctl_user_id: ids) : Ctl::Lot.all).delete_all
        [Ctl::Lineup, Ctl::LineupLog, Ctl::MatchPoint, Ctl::Passkey, Ctl::PushSubscription].each { _1.where(ctl_user_id: ids).delete_all }
        users.order(Arel.sql("CASE role WHEN 'partner' THEN 0 ELSE 1 END")).each do |user|
          user.photo.purge if user.photo.attached?
          user.delete
        end
        Ctl::Setting.write('schedule', 'today' => Ctl::Setting.read('demo')['test_date'])
        keys = ['demo']
        keys << 'rules' if reset_rules
        Ctl::Setting.where(key: keys).delete_all
        Ctl::Setting.where("key = 'audit' OR key LIKE 'auctioneer%'").delete_all unless real
        Ctl::Pool.where(id: made).each(&:destroy) # only the ones the demo made, and only if nobody real joined
      end
      out.puts "Removed #{ids.size} demo logins with their squads, XIs and points, and #{removed.size} test match(es)."
      out.puts "Saved those scorecards to #{backup.relative_path_from(Rails.root)}, so the next test costs no API calls." if removed.any?
      out.puts "Players kept: #{Ctl::Player.count}."
    end
  end
end
