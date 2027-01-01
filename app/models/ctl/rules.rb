module Ctl
  # Every number used for scoring. Defaults are the rulebook; the admin can change any of them
  # at /admin (CTL > Scoring rules). Only changed values are stored.
  module Rules
    class Invalid < StandardError; end

    LIMIT = 500

    GROUPS = {
      'Match' => [['playing_xi', 'Player is in the playing XI', 4], ['franchise_win', 'Your franchise wins', 50]],
      'Batting' => [['run', 'Each run', 1], ['four', 'Each four (extra)', 2], ['six', 'Each six (extra)', 4],
                    ['duck', 'Duck', -5]],
      'Run bonus (only the highest one)' => [['runs_30', '30 runs or more', 4], ['runs_50', '50 runs or more', 5],
                                            ['runs_100', 'Century', 10]],
      'Strike rate (16 balls or more)' => [['sr_below_100', 'Below 100', -6], ['sr_135', '135 to 150', 2], ['sr_150', 'Above 150, up to 170', 4],
                                          ['sr_170', 'Above 170, up to 200', 6], ['sr_200', 'Above 200', 8]],
      'Bowling' => [['wicket', 'Each wicket', 25], ['maiden', 'Each maiden over', 10]],
      'Wicket bonus (only the highest one)' => [['wickets_3', '3 wickets', 5], ['wickets_4', '4 wickets', 8], ['wickets_5', '5 wickets or more', 10]],
      'Economy (more than 2 overs)' => [['eco_3', '3 or less', 10], ['eco_5', 'Above 3, up to 5', 4], ['eco_6', 'Above 5, up to 6', 2],
                                        ['eco_9', '9 to 12', -4], ['eco_above_12', 'Above 12', -6]],
      'Fielding' => [['catch', 'Each catch', 8], ['stumping', 'Each stumping', 12], ['run_out', 'Each run out', 10],
                     ['bowled', 'Bowled bonus (bowler)', 8], ['lbw', 'LBW bonus (bowler)', 8]],
      'Catch bonus (only the highest one)' => [['catches_3', '3 catches', 5], ['catches_4', '4 catches', 8], ['catches_5', '5 catches or more', 10]]
    }.freeze

    DEFAULTS = GROUPS.values.flatten(1).to_h { |key, _, points| [key, points] }.freeze

    # 2.0 -> 2, 0.5 stays 0.5
    def self.tidy(number)
      value = number.to_f.round(2)
      value == value.to_i ? value.to_i : value
    end

    def self.current
      saved = Ctl::Setting.read('rules')['points'].to_h
      DEFAULTS.to_h { |key, points| [key, tidy(saved.fetch(key, points))] }
    end

    def self.clean(input)
      DEFAULTS.to_h do |key, points|
        raw = input.to_h.fetch(key, points).to_s.strip
        unless raw.match?(/\A-?\d{1,3}(\.\d{1,2})?\z/) && raw.to_f.abs <= LIMIT
          raise Invalid, "#{key.humanize}: enter a number between -#{LIMIT} and #{LIMIT}, with at most 2 decimals"
        end

        [key, tidy(raw)]
      end
    end

    # by: who changed it; kept so every owner can see what changed and when
    def self.save!(input, by:)
      before = current
      after = clean(input)
      changes = after.filter_map { |k, v| [k, before[k], v] if before[k] != v }
      return changes if changes.empty?

      history = Ctl::Setting.read('rules')['history'].to_a
      history.unshift('at' => Time.current.iso8601, 'by' => by, 'changes' => changes)
      Ctl::Setting.write('rules', 'points' => after, 'history' => history.first(30))
      changes
    end

    # handles the rules form from both admin screens and returns the message to show
    def self.apply(params, by:)
      values = params[:reset].present? ? DEFAULTS.stringify_keys : params.require(:rules).to_unsafe_h
      changes = save!(values, by: by)
      message = changes.empty? ? 'No values changed' : "Saved #{changes.size} change(s)"
      message += " and recalculated #{Ctl::Scorer.recalculate} match(es)" if params[:recalculate].present?
      message
    end

    def self.history = Ctl::Setting.read('rules')['history'].to_a

    def self.label(key) = GROUPS.values.flatten(1).find { _1.first == key }&.at(1) || key.to_s.humanize
  end
end
