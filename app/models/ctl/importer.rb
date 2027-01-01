module Ctl
  # Players and IPL career stats from Cricbuzz. Safe to run again: it carries on where it stopped.
  module Importer
    def self.run(output = $stdout)
      squads(output)
      stats(output)
    rescue Ctl::Cricbuzz::LimitReached => e
      output.puts "Stopped: #{e.message}. Everything so far is saved; run the task again when the quota resets."
    ensure
      output.puts "#{Ctl::Player.count} players, #{Ctl::Player.where(stats_synced_at: nil).count} still need stats. #{Ctl::Cricbuzz.usage}."
    end

    def self.squads(output)
      base = "/series/v1/#{Ctl::Cricbuzz.series}/squads"
      Ctl::Cricbuzz.get(base)['squads'].to_a.each do |squad|
        next unless squad['squadId']

        heading = nil
        Ctl::Cricbuzz.get("#{base}/#{squad['squadId']}")['player'].to_a.each do |row|
          next heading = row['name'] if row['id'].blank? || row['isHeader'] || row['isheader']

          player = Ctl::Player.find_or_initialize_by(cricbuzz_player_id: row['id'].to_i)
          player.assign_attributes(name: row['name'], team_name: squad['squadType'],
                                   role: role(row['role'].presence || heading))
          flag = row.key?('isoverseas') ? row['isoverseas'] : row['isOverseas']
          player.foreigner = flag unless flag.nil?
          player.save!
        end
        output.puts "Squad saved: #{squad['squadType']}"
      end
    end

    def self.stats(output)
      pending = Ctl::Player.where(stats_synced_at: nil).order(:team_name, :name).to_a
      # first copy what the database already has: no API calls, so nothing can stop it
      copied = pending.count do |player|
        found = saved(player.cricbuzz_player_id)
        found && player.update!(stats: found)
      end
      output.puts "Copied stats for #{copied} players from your database"
      pending.each_with_index do |player, i|
        id = player.cricbuzz_player_id
        stats = saved(id) || fetched(player)
        # One more call for the country, which decides the overseas limit
        country = Ctl::Cricbuzz.get("/stats/v1/player/#{id}")['intlTeam'].to_s
        player.foreigner = country.present? && country.casecmp('India') != 0 unless country.blank?
        player.update!(stats: stats, stats_synced_at: Time.current)
        output.puts "[#{i + 1}/#{pending.size}] #{player.name}"
      rescue Ctl::Cricbuzz::Error => e
        output.puts "Skipped #{player.name}: #{e.message}"
      end
    end

    # IPL numbers already stored by the main app cost no API calls
    def self.saved(id)
      s = ::PlayerStatistic.find_by(cricbuzz_player_id: id)
      return unless s && s.ipl_matches.to_i.positive?

      { 'Matches' => s.ipl_matches, 'Runs' => s.ipl_runs, 'Average' => s.ipl_average&.to_f, 'SR' => s.ipl_strike_rate&.to_f,
        '50s' => s.ipl_fifties, '100s' => s.ipl_hundreds, 'Wickets' => s.ipl_bowling_wickets,
        'Eco' => s.ipl_bowling_economy&.to_f }.compact.transform_values(&:to_s)
    end

    def self.fetched(player)
      id = player.cricbuzz_player_id
      data = column(Ctl::Cricbuzz.get("/stats/v1/player/#{id}/batting"), %w[Matches Runs Highest Average SR 50s 100s])
      return data unless %w[bowler all_rounder].include?(player.role)

      data.merge(column(Ctl::Cricbuzz.get("/stats/v1/player/#{id}/bowling"), %w[Wickets Eco BBI]))
    end

    def self.column(data, keys)
      col = data['headers']&.index('IPL')
      return {} unless col

      data['values'].to_a.to_h { [_1['values'][0], _1['values'][col]] }.slice(*keys)
    end

    def self.role(text)
      case text.to_s.downcase
      when /wk|keeper/ then 'wicket_keeper'
      when /all/ then 'all_rounder'
      when /bowl/ then 'bowler'
      else 'batsman'
      end
    end
  end
end
