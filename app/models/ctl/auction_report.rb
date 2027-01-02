require 'prawn'
require 'stringio'

module Ctl
  # The auction book the admin downloads: cover, biggest buys, the league at a glance,
  # a page per team, then the unsold players. It never names the pool, because owners read it.
  class AuctionReport
    UNSOLD_BASE = 200 # lakh: the base price of every player who went unsold

    W = 595.28 # A4 in points
    H = 841.89
    M = 32     # side margin

    INK = '0A1530'.freeze
    PANEL = '132247'.freeze
    LINE = '27396B'.freeze
    GOLD = 'F5B82E'.freeze
    ORANGE = 'FF7A00'.freeze
    GREEN = '2BD67B'.freeze
    WHITE = 'FFFFFF'.freeze
    MUTED = '9DABD0'.freeze
    ACCENTS = { 'CSK' => 'F9CD05', 'MI' => '2F7DE1', 'RCB' => 'E0263B', 'KKR' => '8B5CF6', 'SRH' => 'FF6A1F',
                'DC' => '3B82F6', 'PBKS' => 'F0445A', 'RR' => 'EC4899', 'GT' => '38BDF8', 'LSG' => '22C1C3' }.freeze
    ROLES = { 'wicket_keeper' => 'Wicket keepers', 'batsman' => 'Batters', 'all_rounder' => 'All rounders', 'bowler' => 'Bowlers' }.freeze
    FONTS = Rails.root.join('vendor/fonts')

    def initialize(pool)
      lots = pool.lots.includes(:player, :owner).to_a
      @sold = lots.select { _1.status == 'sold' }.sort_by { [-_1.price, _1.player.name] }
      @unsold = lots.select { _1.status == 'unsold' }.map(&:player).sort_by(&:name)
      @upcoming = Ctl::Player.count - lots.count { _1.status != 'live' }
      @teams = pool.owners.with_attached_photo.includes(:partners).to_a
      @faces = {}
      @logos = {}
      @images = Ctl::PlayerImage.index
    end

    def render
      @pdf = Prawn::Document.new(page_size: 'A4', margin: 0, compress: true, info: { Title: 'Patel-Predicts auction book', Creator: 'Patel-Predicts' })
      setup_fonts
      cover
      highlights
      overview
      @teams.sort_by { [-spent(_1), _1.team_name] }.each { team_pages(_1) }
      unsold_pages
      footers
      @pdf.render
    end

    private

    def setup_fonts
      @pdf.font_families.update(
        'head' => { normal: FONTS.join('BarlowCondensed_600SemiBold.ttf').to_s, bold: FONTS.join('BarlowCondensed_800ExtraBold.ttf').to_s },
        'body' => { normal: FONTS.join('Manrope_500Medium.ttf').to_s, bold: FONTS.join('Manrope_800ExtraBold.ttf').to_s }
      )
      @pdf.font 'body'
    end

    # ---------- drawing helpers. y is measured from the top of the page

    def fill(color) = @pdf.fill_color(color)

    def box(x, y, w, h, color, radius = 0)
      fill color
      radius.zero? ? @pdf.fill_rectangle([x, H - y], w, h) : @pdf.fill_rounded_rectangle([x, H - y], w, h, radius)
    end

    def outline(x, y, w, h, color, radius, width = 0.8)
      @pdf.stroke_color color
      @pdf.line_width width
      @pdf.stroke_rounded_rectangle([x, H - y], w, h, radius)
    end

    # one line that shrinks, then is cut short, to stay inside its width
    def text(string, x, y, w, size, color: WHITE, face: 'body', style: :normal, align: :left)
      fill color
      string = string.to_s
      # the headline face has no rupee sign, and single lines do not use fallback fonts
      face, style = 'body', :bold if face == 'head' && string.include?('₹')
      @pdf.font(face, style: style) do
        size -= 0.5 while size > 6 && @pdf.width_of(string, size: size) > w
        if @pdf.width_of(string, size: size) > w
          string = string[0...-1] while string.length > 1 && @pdf.width_of("#{string}…", size: size) > w
          string = "#{string.rstrip}…"
        end
        width = @pdf.width_of(string, size: size)
        left = { left: x, center: x + (w - width) / 2.0, right: x + w - width }[align]
        @pdf.draw_text string, at: [left, H - y - size * 0.8], size: size
      end
    end

    def money(lakh) = Ctl::Squad.crore(lakh)

    def new_page(watermark: true)
      @pdf.start_new_page unless @first.nil?
      @first = false
      box(0, 0, W, H, INK)
      # floodlights and the ground
      @pdf.transparent(0.07) do
        fill '6EA8FF'
        @pdf.fill_circle [0, H], 230
        @pdf.fill_circle [W, H], 230
        fill GREEN
        @pdf.fill_ellipse [W / 2, -60], W * 0.85, 150
      end
      return unless watermark && brand

      @pdf.transparent(0.035) { picture(brand, W / 2 - 170, H / 2 - 170, 340, 340, fit: :contain) }
    end

    def title_bar(title, note)
      box(0, 0, W, 74, PANEL)
      box(0, 74, W * 0.62, 3, GOLD)
      box(W * 0.62, 74, W * 0.38, 3, ORANGE)
      text(title, M, 16, W - 150, 30, face: 'head', style: :bold)
      text(note, M, 52, W - 150, 9, color: MUTED)
      picture(brand, W - M - 54, 10, 54, 54, fit: :contain) if brand
    end

    # ---------- pictures. Only JPG and PNG can go into a PDF

    def brand
      return @brand if defined?(@brand)

      @brand = %w[app/assets/images/pp_logo_full.png app/assets/images/pp_mark.png public/pp-icon-512.png]
               .map { Rails.root.join(_1) }.filter_map { readable(_1.binread) if _1.file? }.first
    end

    # the bytes if they can be placed in a PDF (converting a WebP when ImageMagick is there)
    def readable(bytes)
      bytes = to_png(bytes) if bytes && bytes[8, 4] == 'WEBP'.b
      return unless bytes && (bytes.start_with?("\x89PNG".b) || bytes.start_with?("\xFF\xD8".b))

      _, info = @pdf.build_image_object(StringIO.new(bytes))
      [bytes, info.width, info.height]
    rescue StandardError => e
      Rails.logger.warn("[auction book] picture skipped: #{e.class}: #{e.message}")
      nil
    end

    def to_png(bytes)
      require 'open3'
      out, status = Open3.capture2('convert', 'webp:-', '-resize', '600x600>', 'png:-', stdin_data: bytes, binmode: true)
      status.success? ? out : nil
    rescue SystemCallError
      nil
    end

    def face(name)
      @faces.fetch(name) do
        file = Ctl::PlayerImage.find(name, @images) || "ipl/#{name.parameterize(separator: '_')}.jpg"
        path = Rails.root.join(Ctl::PlayerImage::DIR, file)
        @faces[name] = path.file? ? readable(path.binread) : nil
      end
    end

    def team_logo(team)
      @logos.fetch(team.id) do
        file = Ctl::TeamLogo.file(team)
        data = file ? Rails.root.join(Ctl::TeamLogo::IMAGES, file).binread : (team.photo.download if team.photo.attached?)
        @logos[team.id] = data && readable(data)
      rescue StandardError => e # the file is gone after a restart on a server without a disk
        Rails.logger.warn("[auction book] logo of #{team.team_name} skipped: #{e.message}")
        @logos[team.id] = nil
      end
    end

    def crest(code)
      @crests ||= {}
      @crests.fetch(code) do
        path = [code, code.downcase].product(%w[png jpg jpeg]).map { Rails.root.join(Ctl::PlayerImage::DIR, _1.join('.')) }.find(&:file?)
        @crests[code] = path && readable(path.binread)
      end
    end

    # fit :cover fills the box and keeps the top (faces); :contain shows the whole picture
    def picture(image, x, y, w, h, fit: :cover)
      bytes, iw, ih = image
      scale = fit == :cover ? [w.to_f / iw, h.to_f / ih].max : [w.to_f / iw, h.to_f / ih].min
      dw = iw * scale
      dh = ih * scale
      top = fit == :cover ? y : y + (h - dh) / 2
      @pdf.image StringIO.new(bytes), at: [x + (w - dw) / 2, H - top], width: dw, height: dh
    end

    # a picture in a ring, or initials when there is none
    def medallion(image, name, cx, cy, r, ring: GOLD, fit: :cover)
      centre = [cx, H - cy]
      fill(image && fit == :contain ? WHITE : LINE)
      @pdf.fill_circle centre, r
      if image
        @pdf.save_graphics_state do
          @pdf.circle centre, r
          @pdf.add_content 'W n'
          inset = fit == :contain ? r * 0.2 : 0
          picture(image, cx - r + inset, cy - r + inset, (r - inset) * 2, (r - inset) * 2, fit: fit)
        end
      else
        initials = name.to_s.split.first(2).map { _1[0] }.join.upcase
        text(initials, cx - r, cy - r * 0.48, r * 2, r * 0.85, face: 'head', style: :bold, align: :center)
      end
      @pdf.stroke_color ring
      @pdf.line_width [r / 14.0, 0.8].max
      @pdf.stroke_circle centre, r
    end

    def team_mark(team, cx, cy, r) = medallion(team_logo(team), team.team_name, cx, cy, r, ring: accent(team), fit: :contain)
    def accent(team) = ACCENTS.fetch(team.franchise, GOLD)
    def members(team) = [team, *team.partners.sort_by(&:id)].map(&:name).join('  •  ')
    def squad(team) = @sold.select { _1.ctl_user_id == team.id }
    def spent(team) = squad(team).sum(&:price) + team.franchise_price
    def purse_left(team) = Ctl::PURSE - spent(team)
    def rtm_left(team) = Ctl::Rtm.left(team, squad(team).select(&:rtm)).values.count(true)

    # ---------- pages

    def cover
      new_page(watermark: false)
      @pdf.transparent(0.18) do
        @pdf.stroke_color GOLD
        @pdf.line_width 1
        (1..5).each { @pdf.stroke_circle [W / 2, H - 190], 70 + _1 * 34 }
      end
      picture(brand, W / 2 - 100, 78, 200, 200, fit: :contain) if brand
      text('AUCTION NIGHT', M, 300, W - 2 * M, 66, face: 'head', style: :bold, align: :center)
      text("THE OFFICIAL SQUAD BOOK  •  SEASON #{season}", M, 372, W - 2 * M, 12, color: GOLD, style: :bold, align: :center)
      text(Time.current.in_time_zone(Ctl::Lineup::ZONE).strftime('%-d %B %Y'), M, 393, W - 2 * M, 10, color: MUTED, align: :center)

      stats = [[@sold.size, 'players sold'], [money(@sold.sum(&:price)), 'spent on players'], [@teams.size, 'teams'], [@unsold.size, 'unsold']]
      width = (W - 2 * M - 30) / 4
      stats.each_with_index do |(value, label), i|
        x = M + i * (width + 10)
        box(x, 428, width, 66, PANEL, 10)
        box(x + 14, 428, width - 28, 3, i.even? ? GOLD : ORANGE)
        text(value, x + 4, 442, width - 8, 24, face: 'head', style: :bold, align: :center)
        text(label, x + 4, 474, width - 8, 8, color: MUTED, align: :center)
      end

      if (top = @sold.first)
        box(M, 516, W - 2 * M, 150, PANEL, 14)
        outline(M, 516, W - 2 * M, 150, GOLD, 14, 1.4)
        medallion(face(top.player.name), top.player.name, M + 86, 591, 60)
        text('COSTLIEST BUY OF THE NIGHT', M + 170, 540, 330, 11, color: GOLD, style: :bold)
        text(top.player.name, M + 170, 562, 330, 34, face: 'head', style: :bold)
        text(money(top.price), M + 170, 606, 200, 24, color: GREEN, style: :bold)
        text("bought by #{top.owner.team_name}", M + 170, 641, 330, 10, color: MUTED)
      end

      per_row = [(@teams.size / 2.0).ceil, 1].max
      gap = (W - 2 * M) / per_row
      @teams.each_with_index do |team, i|
        cx = M + gap * (i % per_row) + gap / 2
        cy = 712 + (i / per_row) * 62
        team_mark(team, cx, cy, 20)
        text(team.team_name, cx - gap / 2 + 3, cy + 24, gap - 6, 7, color: MUTED, align: :center)
      end
    end

    def season = Time.current.year + (Time.current.month >= 9 ? 1 : 0)

    def highlights
      return if @sold.empty?

      new_page
      title_bar('BIG BUYS', 'The names that emptied the purses')
      @sold.first(8).each_with_index do |lot, i|
        y = 96 + i * 62
        box(M, y, W - 2 * M, 54, PANEL, 10)
        box(M, y + 8, 3, 38, i < 3 ? GOLD : LINE)
        text(i + 1, M + 10, y + 13, 26, 24, face: 'head', style: :bold, color: i < 3 ? GOLD : MUTED, align: :center)
        medallion(face(lot.player.name), lot.player.name, M + 64, y + 27, 21)
        text(lot.player.name, M + 96, y + 9, 240, 18, face: 'head', style: :bold)
        text("#{lot.player.role.humanize}, #{lot.player.team_name}  •  to #{lot.owner.team_name}#{' by RTM' if lot.rtm}", M + 96, y + 34, 300, 8.5, color: MUTED)
        text(money(lot.price), W - M - 140, y + 17, 126, 17, color: GREEN, style: :bold, align: :right)
      end

      y = 96 + [@sold.size, 8].min * 62 + 12
      return if y > 700

      text('Costliest in each role', M, y, 300, 20, face: 'head', style: :bold, color: GOLD)
      width = (W - 2 * M - 30) / 4
      ROLES.keys.each_with_index do |role, i|
        x = M + i * (width + 10)
        box(x, y + 28, width, 108, PANEL, 10)
        lot = @sold.find { _1.player.role == role }
        text(ROLES[role], x + 6, y + 36, width - 12, 8, color: MUTED, align: :center)
        next text('none sold', x + 6, y + 74, width - 12, 9, color: MUTED, align: :center) unless lot

        medallion(face(lot.player.name), lot.player.name, x + width / 2, y + 70, 20)
        text(lot.player.name, x + 6, y + 95, width - 12, 12, face: 'head', style: :bold, align: :center)
        text(money(lot.price), x + 6, y + 114, width - 12, 10, color: GREEN, style: :bold, align: :center)
      end
    end

    def overview
      return if @teams.empty?

      new_page
      title_bar('THE LEAGUE AT A GLANCE', "Purse of #{money(Ctl::PURSE)} for each team, franchise included")
      heads = [['Squad', 292, 40], ['Overseas', 336, 48], ['RTM left', 388, 44], ['Spent', 436, 60], ['Left', 500, 63]]
      text('Team', M + 50, 92, 150, 8, color: MUTED)
      heads.each { |label, x, w| text(label, x, 92, w, 8, color: MUTED, align: :right) }
      row = [(H - 160) / [@teams.size, 1].max, 62].min
      @teams.sort_by { [-spent(_1), _1.team_name] }.each_with_index do |team, i|
        y = 108 + i * row
        box(M, y, W - 2 * M, row - 7, PANEL, 9)
        box(M, y + 7, 3, row - 21, accent(team))
        mid = y + (row - 7) / 2
        team_mark(team, M + 28, mid, [row / 2 - 10, 18].min)
        text(team.team_name, M + 52, mid - 17, 200, 15, face: 'head', style: :bold)
        text(members(team), M + 52, mid + 1, 215, 8, color: GOLD)
        text(Ctl::FRANCHISES[team.franchise] || 'No franchise', M + 52, mid + 12, 215, 7, color: MUTED)
        lots = squad(team)
        values = [lots.size, lots.count { _1.player.foreigner }, rtm_left(team), money(spent(team)), money(purse_left(team))]
        heads.zip(values).each_with_index do |((_, x, w), value), n|
          text(value, x, mid - 7, w, 11, style: :bold, color: n == 4 ? GREEN : WHITE, align: :right)
        end
      end
    end

    def team_header(team, lots, continued)
      new_page
      box(0, 0, W, 150, PANEL)
      box(0, 150, W, 4, accent(team))
      @pdf.transparent(0.12) do
        fill accent(team)
        @pdf.fill_polygon [W * 0.55, H], [W, H], [W, H - 150], [W * 0.72, H - 150]
      end
      team_mark(team, M + 44, 58, 40)
      text(team.team_name + (continued ? ' (continued)' : ''), M + 100, 24, 340, 32, face: 'head', style: :bold)
      text(members(team), M + 100, 64, 340, 11, color: GOLD, style: :bold)
      franchise = Ctl::FRANCHISES[team.franchise]
      text(franchise ? "#{franchise}, bought for #{money(team.franchise_price)}" : 'No franchise', M + 100, 83, 340, 9, color: MUTED)
      if (badge = team.franchise && crest(team.franchise))
        picture(badge, W - M - 66, 24, 66, 66, fit: :contain)
      elsif brand
        picture(brand, W - M - 54, 22, 54, 54, fit: :contain)
      end

      values = [[lots.size, 'players'], [lots.count { _1.player.foreigner }, 'overseas'], [money(lots.sum(&:price)), 'on players'],
                [money(purse_left(team)), 'purse left'], [rtm_left(team), 'RTM left']]
      width = (W - 2 * M - 32) / 5
      values.each_with_index do |(value, label), i|
        x = M + i * (width + 8)
        box(x, 106, width, 36, INK, 7)
        text(value, x + 3, 111, width - 6, 13, style: :bold, color: i == 3 ? GREEN : WHITE, align: :center)
        text(label, x + 3, 129, width - 6, 7, color: MUTED, align: :center)
      end
    end

    def team_pages(team)
      lots = squad(team)
      team_header(team, lots, false)
      return text('No players bought yet', M, 360, W - 2 * M, 14, color: MUTED, align: :center) if lots.empty?

      top = lots.max_by(&:price)
      y = 166
      ROLES.each do |role, label|
        list = lots.select { _1.player.role == role }
        next if list.empty?

        y = grid(list, label, y, onbreak: -> { team_header(team, lots, true) }, height: 50) do |lot, x, cy, w|
          box(x, cy, w, 44, PANEL, 8)
          outline(x, cy, w, 44, lot == top ? GOLD : LINE, 8, lot == top ? 1.3 : 0.6)
          medallion(face(lot.player.name), lot.player.name, x + 23, cy + 22, 17, ring: accent(team))
          text(lot.player.name, x + 46, cy + 6, w - 51, 12, face: 'head', style: :bold)
          text([lot.player.team_name, ('Overseas' if lot.player.foreigner)].compact.join(', '), x + 46, cy + 20, w - 51, 6.5, color: MUTED)
          text(money(lot.price), x + 46, cy + 30, w - 80, 9, color: GREEN, style: :bold)
          next unless lot.rtm

          box(x + w - 31, cy + 29, 26, 11, ORANGE, 3)
          text('RTM', x + w - 31, cy + 31.5, 26, 7, style: :bold, color: INK, align: :center)
        end
      end
    end

    # cards three to a row under a heading, going on to a new page when the space runs out
    def grid(items, label, y, onbreak:, height:)
      width = (W - 2 * M - 16) / 3
      heading = lambda do |at, name|
        text(name, M, at, 240, 16, face: 'head', style: :bold, color: GOLD)
        text(items.size, W - M - 60, at + 3, 60, 10, color: MUTED, align: :right)
        box(M, at + 19, W - 2 * M, 0.8, LINE)
      end
      if y + 25 + height > H - 36
        onbreak.call
        y = 166
      end
      heading.call(y, label)
      y += 25
      items.each_slice(3) do |row|
        if y + height > H - 36
          onbreak.call
          heading.call(166, "#{label} (continued)")
          y = 191
        end
        row.each_with_index { |item, i| yield item, M + i * (width + 8), y, width }
        y += height
      end
      y + 6
    end

    def unsold_pages
      header = lambda do
        new_page
        title_bar('UNSOLD PLAYERS', "#{@unsold.size} players, each with a base price of #{money(UNSOLD_BASE)}")
        note = @upcoming.positive? ? "#{@upcoming} players had not come up for auction when this was made." : ''
        text(note, M, 88, W - 2 * M, 8, color: MUTED)
      end
      header.call
      return text('Every player who came up was sold', M, 360, W - 2 * M, 14, color: MUTED, align: :center) if @unsold.empty?

      y = 110
      ROLES.each do |role, label|
        list = @unsold.select { _1.role == role }
        next if list.empty?

        # grid restarts lower after a team header, which is taller than this one; that only leaves more room
        y = grid(list, label, y, onbreak: header, height: 42) do |player, x, cy, w|
          box(x, cy, w, 36, PANEL, 7)
          medallion(face(player.name), player.name, x + 20, cy + 18, 14, ring: LINE)
          text(player.name, x + 39, cy + 5, w - 44, 11, face: 'head', style: :bold)
          text([player.team_name, ('Overseas' if player.foreigner)].compact.join(', '), x + 39, cy + 18, w - 44, 6.5, color: MUTED)
          text("Base #{money(UNSOLD_BASE)}", x + 39, cy + 26, w - 44, 7, color: GOLD, style: :bold)
        end
      end
    end

    def footers
      total = @pdf.page_count
      (2..total).each do |number|
        @pdf.go_to_page(number)
        text('PATEL-PREDICTS  •  CRICKET TYCOON LEAGUE', M, H - 22, 300, 7, color: MUTED, style: :bold)
        text("#{number} / #{total}", W - M - 60, H - 22, 60, 7, color: MUTED, align: :right)
      end
    end
  end
end
