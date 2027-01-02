module Ctl
  # The admin's control room: fix anything in the auction or in scoring from the browser.
  # Every change is written to Ctl::Audit, which all owners can read.
  class DeskController < ApplicationController
    class Problem < StandardError; end

    TABS = { 'pools' => 'Pools', 'teams' => 'Teams', 'squads' => 'Squads', 'xi' => 'Playing XI', 'scoring' => 'Scoring', 'rules' => 'Rules',
             'schedule' => 'Schedule', 'reset' => 'Reset', 'log' => 'Log' }.freeze
    TASKS = %w[owner_update person_add person_remove passkeys_clear player_add lot_update lot_release live_cancel unsold_return
               xi_save xi_delete score recalculate match_delete point_update adjust adjust_delete rules_save push_all
               pool_create pool_rename pool_delete pool_assign admin_set
               auction_reset schedule_import schedule_load schedule_delete schedule_date].freeze
    # these change something every pool sees
    SHARED = %w[score recalculate match_delete rules_save pool_create pool_rename pool_delete pool_assign admin_set
                schedule_import schedule_load schedule_delete schedule_date].freeze

    protect_from_forgery with: :exception
    before_action :authenticate_ctl_user!
    before_action { head :forbidden unless current_ctl_user.admin? }
    layout 'ctl'
    helper CtlHelper

    def show
      @tab = TABS.key?(params[:tab]) ? params[:tab] : 'teams'
      @tab = 'pools' unless current_pool
      @owners = current_pool ? current_pool.owners.to_a : []
      @team = @owners.find { _1.id == params[:team].to_i } || @owners.first
      @week = week_param
    end

    # the auction of the pool on screen, as a PDF
    def auction_book
      return redirect_to(ctl_desk_path, alert: 'Create a pool first, in the Pools tab') unless current_pool

      send_data Ctl::AuctionReport.new(current_pool).render, type: 'application/pdf', disposition: 'attachment',
                filename: "patel-predicts-auction-#{Time.current.strftime('%-d-%b-%Y').downcase}.pdf"
    end

    def run
      task = params[:task].to_s
      return head(:not_found) unless TASKS.include?(task)

      raise Problem, 'Create a pool first, in the Pools tab' unless current_pool || SHARED.include?(task)

      pool = current_pool unless SHARED.include?(task)
      message = ActiveRecord::Base.transaction { send(task) }
      # owners are never told about pools: those entries stay in the admin's log
      Ctl::Audit.add(message, by: current_ctl_user.name, pool: pool, admin: task.start_with?('pool_', 'admin_'))
      Ctl::State.broadcast_all
      back(notice: message)
    rescue Problem, Ctl::Lot::Error, Ctl::Fixture::Error, Ctl::Rules::Invalid, ActiveRecord::ActiveRecordError, ActionController::ParameterMissing => e
      back(alert: e.message)
    rescue StandardError => e # the cricket API: quota, key, network
      Rails.logger.error("[ctl desk] #{e.class}: #{e.message}")
      back(alert: e.message)
    end

    private

    def back(flash) = redirect_to(ctl_desk_path(tab: params[:tab], team: params[:team], week: params[:week]), flash)

    def week_param
      date = Date.iso8601(params[:week].to_s)
      date.beginning_of_week(:monday)
    rescue ArgumentError
      Ctl::Lineup.target_week
    end

    def lakh(value) = (value.to_s.to_d * 100).to_i
    def owner(id) = current_pool.owners.find(id)
    def sold_lot = current_pool.lots.where(status: 'sold').find(params[:lot_id])
    def force? = params[:force] == '1'

    # ---------- pools

    def pool_create
      pool = Ctl::Pool.create!(name: params[:name])
      session[:ctl_pool_id] = pool.id
      "Created #{pool.name}"
    end

    def pool_rename
      pool = Ctl::Pool.find(params[:id])
      was = pool.name
      pool.update!(name: params[:name])
      "Renamed #{was} to #{pool.name}"
    end

    def pool_delete
      pool = Ctl::Pool.find(params[:id])
      raise Problem, pool.errors.full_messages.to_sentence unless pool.destroy

      "Deleted #{pool.name}"
    end

    # params[:assign] is { team id => pool id or blank }
    def pool_assign
      wanted = params.require(:assign).to_unsafe_h.transform_keys(&:to_i)
      moves = Ctl::User.where(role: %w[owner admin], id: wanted.keys).order(:id).to_a.filter_map do |user|
        target = wanted[user.id].presence && Ctl::Pool.find(wanted[user.id])
        [user, user.pool, target] if user.pool_id != target&.id
      end
      return 'No team changed its pool' if moves.empty?

      # empty the old seats first, so two full pools can swap teams
      moves.each { |user, from, _| user.update!(pool: nil) if from }
      moves.each { |user, _, to| user.update!(pool: to) if to }
      moves.each { |user, _, to| Ctl::Push.notify(user.id, 'Your team is ready 🏏', "#{user.team_name} can now open the auction room.") if to }
      moves.map { |user, from, to| "#{user.team_name} from #{from&.name || 'no pool'} to #{to&.name || 'no pool'}" }.join(', ').then { "Moved #{_1}" }
    end

    # ---------- start again

    def auction_reset
      raise Problem, 'Type RESET in the box to confirm' unless params[:confirm].to_s.strip == 'RESET'

      pools = params[:scope] == 'all' ? Ctl::Pool.order(:id).to_a : [current_pool]
      done = Ctl::Reset.auction!(pools)
      "Auction reset for #{params[:scope] == 'all' ? 'every pool' : current_pool.name}: #{done[:players]} sold players are back, " \
        "#{done[:teams]} teams have #{Ctl::Squad.crore(Ctl::PURSE)} and both RTM cards, XIs and points cleared"
    end

    # ---------- schedule

    def schedule_import
      text = params[:file].present? ? params[:file].read.force_encoding('UTF-8') : params[:csv]
      raise Problem, 'Choose a CSV file or paste the lines' if text.blank?

      "Saved #{Ctl::Fixture.load_csv(text)} matches to the schedule"
    end

    def schedule_load = "Loaded the IPL 2026 schedule: #{Ctl::Fixture.load_file} matches"

    def schedule_delete
      scope = params[:number] == 'all' ? Ctl::Fixture.all : Ctl::Fixture.where(number: params[:number])
      "Removed #{scope.delete_all} match(es) from the schedule"
    end

    def schedule_date
      value = params[:today].presence && Date.iso8601(params[:today])
      Ctl::Setting.write('schedule', 'today' => value&.iso8601)
      value ? "Schedule test date set to #{value.strftime('%-d %b %Y')}" : 'Schedule is back to today’s date'
    rescue ArgumentError
      raise Problem, 'Pick a valid date'
    end

    # ---------- teams and people

    def owner_update
      user = owner(params[:id])
      code = params[:franchise].presence
      raise Problem, 'Unknown franchise' if code && !Ctl::FRANCHISES.key?(code)
      raise Problem, 'Another team already has that franchise' if code && current_pool.owners.where.not(id: user.id).where(franchise: code).exists?

      attrs = { name: params[:name], team_name: params[:team_name], email: params[:email], franchise: code,
                franchise_price: code ? lakh(params[:franchise_price]) : 0, rtm_used: params[:rtm_used].to_i.clamp(0, 2) }
      attrs[:password] = params[:password] if params[:password].present?
      user.update!(attrs)
      user.partners.update_all(team_name: user.team_name)
      "Updated team #{user.team_name}#{', new password set' if params[:password].present?}"
    end

    def admin_set
      user = Ctl::User.find(params[:id])
      on = params[:on] == '1'
      raise Problem, 'You cannot remove your own admin access' if !on && user == current_ctl_user

      user.role = 'owner' if !on && user.role == 'admin' && user.pool_id
      raise Problem, 'This account has no team, so it stays an admin' if !on && user.role == 'admin'

      user.update!(is_admin: on)
      on ? "#{user.name} is now an admin too" : "#{user.name} is no longer an admin"
    end

    def person_add
      partner = params[:team_id].present?
      team = partner ? owner(params[:team_id]) : nil
      user = Ctl::User.new(name: params[:name], email: params[:email], password: params[:password],
                           team_name: partner ? team.team_name : params[:team_name], role: partner ? 'partner' : 'owner', team_id: team&.id,
                           pool: (current_pool unless partner))
      user.photo.attach(params[:photo]) if params[:photo].present?
      user.save!
      partner ? "Added #{user.name} as a partner of #{team.team_name}" : "Added new team #{user.team_name}"
    end

    def person_remove
      user = Ctl::User.where(role: %w[owner partner]).find(params[:id])
      if user.owner?
        used = user.lots.exists? || user.partners.exists? || Ctl::Lineup.where(ctl_user_id: user.id).exists? || Ctl::MatchPoint.where(ctl_user_id: user.id).exists?
        raise Problem, 'Release this team’s players and remove its partners, XIs and points first' if used
      end
      user.photo.purge if user.photo.attached?
      user.destroy!
      "Removed #{user.name} (#{user.email})"
    end

    def passkeys_clear
      user = Ctl::User.find(params[:id])
      "Removed #{user.passkeys.destroy_all.size} passkey(s) of #{user.name}"
    end

    # ---------- squads

    def player_add
      team = owner(params[:team_id])
      player = Ctl::Player.find(params[:player_id])
      price = lakh(params[:price])
      lot = current_pool.lots.find_or_initialize_by(player: player)
      raise Problem, "#{player.name} is already in a squad" if lot.status == 'sold'

      Ctl::Squad.check!(team, player, price) unless force?
      lot.update!(status: 'sold', owner: team, price: price, rtm: false)
      Ctl::Push.notify(team.id, "#{player.name} added to your squad", "The admin added #{player.name} for #{Ctl::Squad.crore(price)}.")
      "Added #{player.name} to #{team.team_name} for #{Ctl::Squad.crore(price)}#{' (limits overridden)' if force?}"
    end

    def lot_update
      lot = sold_lot
      team = owner(params[:team_id])
      price = lakh(params[:price])
      was = "#{lot.owner.team_name} at #{Ctl::Squad.crore(lot.price)}"
      Ctl::Squad.check!(team, lot.player, price, except: lot) unless force?
      if lot.rtm && team.id != lot.ctl_user_id
        lot.owner.decrement!(:rtm_used)
        lot.rtm = false
      end
      lot.update!(owner: team, price: price)
      "Changed #{lot.player.name}: #{was}, now #{team.team_name} at #{Ctl::Squad.crore(price)}"
    end

    def lot_release
      lot = sold_lot
      text = "Released #{lot.player.name} from #{lot.owner.team_name}, #{Ctl::Squad.crore(lot.price)} back to the purse"
      Ctl::Push.notify(lot.ctl_user_id, "#{lot.player.name} released", 'The admin removed this player from your squad.')
      lot.undo!
      text
    end

    def live_cancel
      lot = current_pool.lots.find_by!(status: 'live')
      lot.destroy!
      "Cancelled the live lot of #{lot.player.name}"
    end

    def unsold_return
      scope = current_pool.lots.where(status: 'unsold')
      scope = scope.where(player_id: params[:player_id]) if params[:player_id].present?
      "Returned #{scope.destroy_all.size} unsold player(s) to the auction"
    end

    # ---------- playing XI

    def xi_save
      team = owner(params[:team])
      week = week_param
      lineup = Ctl::Lineup.find_or_initialize_by(ctl_user_id: team.id, week_start: week)
      # a week already started must still count, so the XI is stamped the Sunday before it
      stamp = week <= Ctl::Lineup.week_of(Time.current) ? week.in_time_zone(Ctl::Lineup::ZONE) - 1.hour : Time.current
      lineup.assign_attributes(player_ids: Array(params[:player_ids]).map(&:to_i).uniq, created_at: stamp, actor: 'Admin')
      lineup.save!
      Ctl::Push.notify(team.id, 'XI updated by admin', "Your XI for the week of #{week.strftime('%-d %b')} was set by the admin.", path: '/ctl/team')
      "Set the XI of #{team.team_name} for the week of #{week.strftime('%-d %b')}. Recalculate if matches of that week are already scored"
    end

    def xi_delete
      team = owner(params[:team])
      lineup = Ctl::Lineup.find_by!(ctl_user_id: team.id, week_start: week_param)
      lineup.actor = 'Admin'
      lineup.destroy!
      "Deleted the XI of #{team.team_name} for the week of #{week_param.strftime('%-d %b')}"
    end

    # ---------- scoring

    def score
      id = params[:match_id].to_s.strip.presence
      count = Ctl::Scorer.run(id)
      "Scored #{count} match(es)#{" (match #{id})" if id}. #{Ctl::Cricbuzz.usage}"
    end

    def recalculate = "Recalculated #{Ctl::Scorer.recalculate} match(es) from the saved scorecards"

    def match_delete
      match = Ctl::Match.find_by!(match_id: params[:match_id])
      Ctl::MatchPoint.where(match_id: match.match_id).delete_all
      match.destroy!
      "Deleted match #{match.title} (#{match.match_id}) and its points"
    end

    def points_value
      raw = params[:points].to_s.strip
      raise Problem, 'Enter points as a number, at most 2 decimals' unless raw.match?(/\A-?\d{1,5}(\.\d{1,2})?\z/)

      raw.to_d
    end

    def point_update
      row = Ctl::MatchPoint.find(params[:id])
      was = Ctl::Rules.tidy(row.points)
      row.update!(points: points_value, counted: params[:counted] == '1')
      name = row.player&.name || 'franchise result'
      "Edited #{name} in #{row.title} for #{owner(row.ctl_user_id).team_name}: #{was} to #{Ctl::Rules.tidy(row.points)}, #{row.counted ? 'counted' : 'not counted'}"
    end

    def adjust
      team = owner(params[:team_id])
      reason = params[:reason].to_s.strip
      raise Problem, 'Write the reason: owners will see it' if reason.empty?

      points = points_value
      Ctl::MatchPoint.create!(ctl_user_id: team.id, match_id: "ADJ-#{SecureRandom.hex(4)}", title: reason,
                              points: points, breakdown: [[reason, Ctl::Rules.tidy(points)]], counted: true)
      Ctl::Push.notify(team.id, "Points adjusted: #{Ctl::Rules.tidy(points)}", reason, path: '/ctl/points')
      "Adjustment of #{Ctl::Rules.tidy(points)} points for #{team.team_name}: #{reason}"
    end

    def adjust_delete
      row = Ctl::MatchPoint.where(ctl_user_id: current_pool.owners.select(:id)).where('match_id LIKE ?', 'ADJ-%').find(params[:id])
      row.destroy!
      "Removed the adjustment “#{row.title}”"
    end

    def rules_save = "Scoring rules: #{Ctl::Rules.apply(params, by: current_ctl_user.email)}"

    def push_all
      title = params[:title].to_s.strip
      body = params[:body].to_s.strip
      raise Problem, 'Write a title and a message' if title.empty? || body.empty?

      everyone = params[:everyone] == '1'
      Ctl::Push.notify((everyone ? Ctl::User.owners : current_pool.owners).pluck(:id), title, body)
      "Sent a message to all teams#{' of every pool' if everyone}: #{title}"
    end
  end
end
