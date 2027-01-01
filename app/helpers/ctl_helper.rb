module CtlHelper
  ICONS = {
    'batsman' => ['Batter', '<path d="M13 7l4 4-8.500 8.500a2.800 2.800 0 01-4-4zM15 9l4-4M17.500 3.500l3 3"/>'],
    'wicket_keeper' => ['Keeper', '<path d="M7 21v-5l-3-5a1.7 1.7 0 013-1.6L8 11V5a1.5 1.5 0 013 0v4-5.500a1.500 1.500 0 013 0V9V5a1.500 1.500 0 013 0v6-3a1.500 1.500 0 013 0v7l-3 6z"/>'],
    'all_rounder' => ['All-rounder', '<path d="M11 3l5 5-7 7-5-5zM6.500 12.500L2 17"/><circle cx="17" cy="17" r="4"/><path d="M15 14.500c1 1.500 1 3.500 0 5"/>'],
    'bowler' => ['Bowler', '<circle cx="12" cy="12" r="8.500"/><path d="M9 4c3 4 3 12 0 16M15 4c-3 4-3 12 0 16"/>'],
    'volleyball' => ['Volleyball', '<circle cx="12" cy="12" r="9"/><path d="M12 3c2.500 2.500 3 6 1 9M13 12c-3 2-6.500 1.500-9.500-1.500M13 12c3 1 4.500 4 4 7.500"/>'],
    'overseas' => ['Overseas', '<path d="M21 4l-7 7 3 9-2 1-4-7-4 4v3l-2 1-1-4-3-1 1-2h3l4-4-7-4 1-2 9 3 7-7c2-1 3 1 2 3z"/>']
  }.freeze

  def ctl_icon(key)
    label, path = ICONS.fetch(key.to_s, ICONS['batsman'])
    content_tag(:svg, path.html_safe, class: "ic ic-#{key}", viewBox: '0 0 24 24', role: 'img', 'aria-label': label)
  end

  def ctl_logo(name, css, alt = 'Patel-Predicts')
    image_tag("#{name}.png", alt: alt, class: "#{css} on-dark") + image_tag("#{name}_light.png", alt: alt, class: "#{css} on-light")
  end

  def ctl_face(name, css = 'avatar')
    src = Ctl::State.face(name)
    content_tag(:div, src ? image_tag(src, alt: '', loading: 'lazy') : name.split.map { _1[0] }.first(2).join, class: css)
  end

  # a franchise badge: its logo if the image is there, else its initials
  def ctl_crest(code)
    src = Ctl::State.logo(code)
    content_tag(:span, src ? image_tag(src, alt: '') : code, class: "wk-crest fc-#{code.downcase}")
  end

  def ctl_pts(number) = Ctl::Rules.tidy(number)

  def ctl_time(time) = time.in_time_zone(Ctl::Lineup::ZONE).strftime('%a %-d %b, %-l:%M %p')

  def ctl_week(start) = "#{start.strftime('%-d %b')} to #{(start + 6).strftime('%-d %b')}"

  def ctl_scoreline(stats)
    lines = []
    if (b = stats['batting'])
      lines << "#{b['runs']} runs off #{b['balls']} balls, #{b['fours']}x4 #{b['sixes']}x6, SR #{b['sr']}"
      lines << (b['out'].presence || 'did not get out')
    end
    if (w = stats['bowling'])
      lines << "#{pluralize(w['wickets'], 'wicket')} for #{w['runs']} in #{w['overs']} overs, #{pluralize(w['maidens'], 'maiden')}, economy #{w['economy']}"
    end
    names = { 'catches' => 'catch', 'stumpings' => 'stumping', 'runouts' => 'run out', 'bowled' => 'bowled', 'lbw' => 'LBW' }
    fielding = stats['fielding'].to_h.map { |kind, n| "#{n} #{names[kind]}" }
    lines << "In the field: #{fielding.join(', ')}" if fielding.any?
    lines
  end
end
