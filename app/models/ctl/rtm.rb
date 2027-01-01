module Ctl
  # Each team has two Right To Match cards: one only for a bowler, the other only for a non-bowler.
  module Rtm
    NAMES = { bowler: 'bowler', other: 'non-bowler' }.freeze

    def self.kind(player) = player.role == 'bowler' ? :bowler : :other

    # { bowler: true, other: false }. rtm_lots are the sold lots this team won by RTM.
    def self.left(team, rtm_lots)
      used = rtm_lots.map { kind(_1.player) }.uniq
      # cards the admin marked as used by hand, with no player behind them
      extra = team.rtm_used - rtm_lots.size
      used |= (%i[other bowler] - used).first(extra) if extra.positive?
      NAMES.keys.index_with { !used.include?(_1) }
    end

    # the franchise owner who could match a bid on this player
    def self.holder(player, teams)
      name = player.team_name.to_s.strip
      code = Ctl::FRANCHISES.find { |k, v| [k, v].any? { _1.casecmp?(name) } }&.first
      code && teams.find { _1.franchise == code }
    end
  end
end
