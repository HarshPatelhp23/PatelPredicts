module Ctl
  # Moves what cost API calls (players, their stats, scorecards) and the schedule between databases.
  # Owners, squads, XIs and points are never copied.
  module DataTransfer
    FILE = 'db/data/ctl_data.json'.freeze

    def self.collect
      plain = ->(scope) { scope.map { _1.attributes.except('id', 'created_at', 'updated_at') } }
      { 'players' => plain.(Ctl::Player.order(:id)), 'fixtures' => plain.(Ctl::Fixture.order(:number)),
        'matches' => plain.(Ctl::Match.order(:played_at)), 'rules' => Ctl::Setting.read('rules'),
        'auction_players' => Spl::PlayerTransfer.collect }
    end

    def self.export(path = Rails.root.join(FILE))
      data = collect
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, JSON.pretty_generate(data))
      data
    end

    # Adds what is missing and updates what exists. Nothing is deleted, so it is safe to run again.
    def self.import(data)
      data = JSON.parse(data.to_json) # times become text, whichever way the data arrived
      Ctl::Player.transaction do
        data['players'].each { upsert(Ctl::Player, 'cricbuzz_player_id', _1) }
        data['fixtures'].each { upsert(Ctl::Fixture, 'number', _1) }
        data['matches'].each { upsert(Ctl::Match, 'match_id', _1) }
        Ctl::Setting.write('rules', data['rules']) if data['rules'].present? && Ctl::Setting.read('rules').empty?
      end
      spl = Spl::PlayerTransfer.import(data['auction_players'].to_a)
      { players: Ctl::Player.count, fixtures: Ctl::Fixture.count, matches: Ctl::Match.count, 'SPL auction players': spl }
    end

    def self.upsert(model, key, row) = model.find_or_initialize_by(key => row[key]).update!(row)
  end
end
