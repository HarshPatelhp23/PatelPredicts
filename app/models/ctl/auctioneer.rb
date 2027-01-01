module Ctl
  # The host on the podium. Images are in public/auctioneers. Rename or add entries here.
  module Auctioneer
    ALL = {
      'basanti' => ['Basanti', 'Non-stop talker'],
      'geet' => ['Geet', 'Her own favourite'],
      'rosy' => ['Rosy', 'Old-school glamour'],
      'mona' => ['Mona Darling', 'Boardroom boss'],
      'chameli' => ['Chameli', 'Full filmi drama']
    }.freeze

    COOLDOWN = 20 # seconds between changes, so nobody spams the room

    SHOUTOUTS = [
      "Mmm, %{owner}. Of all the voices in the world, you wanted mine. Good choice.",
      "%{owner}, you called and I came. Now try not to blush in front of everyone.",
      "Hello, %{owner}. %{host} is all yours tonight. Your purse, sadly, is not.",
      "Oh, %{owner}. Choosing me was the smartest thing you have done all auction.",
      "%{owner}, stop staring at me and look at your squad. One of us needs attention.",
      "I heard %{owner} missed me. Sweet. Now miss a few overpriced players too.",
      "%{owner}, sit closer. I want to hear exactly how you lost that last bid.",
      "Such good taste, %{owner}. If only it showed in your team.",
      "%{owner}, I will whisper sold for you. All you have to do is afford it.",
      "%{host} has arrived, and %{owner} suddenly remembered how to smile.",
      "Careful, %{owner}. One look from me and you will bid your whole purse.",
      "%{owner}, you chose me over a fast bowler. I am flattered. Your team is not.",
      "Darling %{owner}, raise that paddle slowly. I like to enjoy the suspense.",
      "%{owner} wants my attention. Win one player and you might just get it.",
      "Everyone, look at %{owner}, pretending not to be excited that %{host} is here."
    ].freeze

    def self.key(pool) = "auctioneer:#{pool.id}" # every pool's room has its own host

    def self.current_code(pool)
      code = Ctl::Setting.read(key(pool))['code']
      ALL.key?(code) ? code : ALL.keys.first
    end

    def self.card(code)
      name, style = ALL.fetch(code)
      { code: code, name: name, style: style, image: "/auctioneers/#{code}.svg" }
    end

    # owner: whose name gets the shoutout; by: who pressed the button. Returns the room event.
    def self.change!(pool, code, owner:, by:)
      raise Ctl::Lot::Error, 'Pick an auctioneer from the list' unless ALL.key?(code)
      raise Ctl::Lot::Error, "#{ALL[code].first} is already on the podium" if code == current_code(pool)

      setting = Ctl::Setting.find_by(key: key(pool))
      wait = setting ? COOLDOWN - (Time.current - setting.updated_at) : 0
      raise Ctl::Lot::Error, "Just changed. Try again in #{wait.ceil} seconds." if wait.positive?

      last = setting&.value.to_h['line']
      line = (SHOUTOUTS.each_index.to_a - [last]).sample
      Ctl::Setting.write(key(pool), 'code' => code, 'line' => line)
      name = owner.team_name
      { type: 'auctioneer', host: card(code), owner: name,
        requested_by: by.id == owner.id ? nil : by.team_name,
        text: format(SHOUTOUTS[line], owner: name, host: ALL[code].first) }
    end
  end
end
