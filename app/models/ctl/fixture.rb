require 'csv'

module Ctl
  # The IPL schedule. Stored here so that showing it never costs a cricket API call.
  class Fixture < ApplicationRecord
    FILE = 'db/data/ipl_2026_schedule.csv'.freeze
    HEADERS = %w[number date time home away venue city].freeze
    class Error < StandardError; end

    validates :number, :starts_at, :home, :away, presence: true
    validates :home, :away, inclusion: { in: Ctl::FRANCHISES.keys }
    validate { errors.add(:away, 'must be a different team') if home == away }

    def self.zone = Time.find_zone!(Ctl::Lineup::ZONE)

    # Adds or updates matches by their number. Columns: number,date,time,home,away,venue,city
    def self.load_csv(text)
      rows = CSV.parse(text.to_s.sub("\uFEFF", '').strip, headers: true, header_converters: ->(h) { h.to_s.strip.downcase })
      missing = %w[number date time home away] - rows.headers.to_a
      raise Error, "The first line must name the columns: #{HEADERS.join(',')}" if missing.any?

      transaction do
        rows.each.with_index(2) do |row, line|
          values = row.to_h.transform_values { _1.to_s.strip }
          match = find_or_initialize_by(number: Integer(values['number'], 10))
          match.assign_attributes(starts_at: zone.parse("#{Date.iso8601(values['date'])} #{values['time']}"),
                                  home: values['home'].upcase, away: values['away'].upcase,
                                  venue: values['venue'], city: values['city'])
          match.save!
        rescue ArgumentError, TypeError, ActiveRecord::RecordInvalid => e
          raise Error, "Line #{line}: #{e.message}"
        end
      end
      rows.size
    end

    def self.load_file = load_csv(Rails.root.join(FILE).read)

    # The admin can pretend it is another day, to test with a season that is already over
    def self.test_date
      value = Ctl::Setting.read('schedule')['today'].presence
      value && Date.iso8601(value)
    end

    def self.today = test_date || Ctl::Lineup.now.to_date
    def self.this_week = today.beginning_of_week(:monday)

    def self.in_week(monday)
      from = monday.in_time_zone(Ctl::Lineup::ZONE)
      where(starts_at: from...(from + 7.days)).order(:starts_at, :number).to_a
    end

    # The XI week that plays the matches shown for a week. The same week unless a test date is set.
    def self.lineup_week(shown) = Ctl::Lineup.week_of(Time.current) + (shown - this_week).to_i
    def self.shown_week(lineup_week) = this_week + (lineup_week - Ctl::Lineup.week_of(Time.current)).to_i

    # { 'MI' => [matches] }
    def self.by_team(list)
      list.each_with_object(Hash.new { |h, k| h[k] = [] }) do |match, found|
        found[match.home] << match
        found[match.away] << match
      end
    end

    def self.code_for(team_name)
      name = team_name.to_s.strip
      Ctl::FRANCHISES.find { |code, full| [code, full].any? { _1.casecmp?(name) } }&.first
    end

    def against(code) = code == home ? away : home
    def local = starts_at.in_time_zone(Ctl::Lineup::ZONE)
  end
end
