module Ctl
  class RoomController < ApplicationController
    protect_from_forgery with: :exception
    before_action :authenticate_ctl_user!
    before_action :auctioneer!, except: %i[show photo auctioneer]
    before_action :require_pool!
    layout 'ctl'

    def show
      @state = Ctl::State.call(current_pool)
    end

    def photo
      team = current_team
      if team.update(photo: params.require(:photo))
        Ctl::State.broadcast(current_pool)
        redirect_to ctl_root_path
      else
        redirect_to ctl_root_path, alert: team.errors.full_messages.to_sentence
      end
    end

    def spin = act { { type: 'spin' }.merge(Ctl::Lot.spin!(current_pool)) }

    # players the auctioneer can still put up: not sold (unsold ones may come back)
    def search
      q = params[:q].to_s.strip
      return render(json: []) if q.length < 2

      status = current_pool.lots.pluck(:player_id, :status).to_h
      found = Ctl::Player.where.not(id: status.select { _2 == 'sold' }.keys)
                         .where('name ILIKE ?', "%#{Ctl::Player.sanitize_sql_like(q)}%").order(:name).limit(8)
      render json: found.map { { id: _1.id, name: _1.name, team: _1.team_name, role: _1.role.humanize, overseas: _1.foreigner, unsold: status[_1.id] == 'unsold' } }
    end

    def pick
      act do
        Ctl::Lot.pick!(current_pool, params[:player_id])
        { type: 'pick' }
      end
    end

    def sell
      act do
        lot = current_pool.lots.find_by!(status: 'live')
        lot.sell!(current_pool.owners.find(params[:owner_id]), lakh, params[:rtm] == '1')
        notify_sale(lot)
        { type: 'sold', name: lot.player.name, team: lot.owner.team_name, price: lot.price, rtm: lot.rtm }
      end
    end

    def unsold
      act do
        current_pool.lots.find_by!(status: 'live').update!(status: 'unsold')
        nil
      end
    end

    # unsold players go back on the wheel: one of them, or all
    def requeue
      act do
        scope = current_pool.lots.where(status: 'unsold')
        scope = scope.where(player_id: params[:player_id]) if params[:player_id].present?
        names = scope.includes(:player).map { _1.player.name }
        raise Ctl::Lot::Error, 'No unsold player to bring back' if names.empty?

        scope.destroy_all
        text = names.one? ? "#{names.first} is back on the wheel" : "#{names.size} unsold players are back on the wheel"
        Ctl::Audit.add(text, by: current_ctl_user.name, pool: current_pool)
        nil
      end
    end

    def undo
      act do
        current_pool.lots.where(status: 'sold').order(:updated_at).last&.undo!
        nil
      end
    end

    # everything back to before the auction, for the pool on screen
    def reset
      act do
        done = Ctl::Reset.auction!(current_pool)
        Ctl::Audit.add("Auction reset: #{done[:players]} sold players are back in the auction", by: current_ctl_user.name, pool: current_pool)
        { type: 'reset' }
      end
    end

    # Rule 02: the 10th franchise costs the average of the first nine
    def franchise
      act do
        owner = current_pool.owners.find(params[:owner_id])
        code = params[:code]
        taken = owner.franchise || current_pool.owners.where(franchise: code).exists?
        raise Ctl::Lot::Error, 'Franchise or owner already assigned' if taken || !Ctl::FRANCHISES.key?(code)

        done = current_pool.owners.where.not(franchise: nil)
        price = done.count == 9 ? (done.sum(:franchise_price) / 9.0).round : lakh
        room = Ctl::Squad.franchise_room(owner)
        raise Ctl::Lot::Error, "A franchise starts at ₹1 Cr. This team can pay at most #{Ctl::Squad.crore(room)} and still buy #{Ctl::SQUAD_MIN} players" unless price >= 100 && price <= room

        owner.update!(franchise: code, franchise_price: price)
        Ctl::Push.notify(owner.id, "#{Ctl::FRANCHISES[code]} is yours!", "#{owner.team_name} bought #{code} for #{Ctl::Squad.crore(price)}.")
        { type: 'franchise', name: Ctl::FRANCHISES[code], team: owner.team_name, price: price, logo: Ctl::State.logo(code) }
      end
    end

    # any owner can ask for a different host; the whole room hears the shoutout
    def auctioneer
      act do
        owner = current_pool.owners.find(params[:owner_id])
        Ctl::Auctioneer.change!(current_pool, params[:code].to_s, owner: owner, by: current_team.admin? ? current_ctl_user : current_team)
      end
    end

    private

    def notify_sale(lot)
      count = lot.owner.lots.where(status: 'sold').count
      Ctl::Push.notify(lot.ctl_user_id, "SOLD! #{lot.player.name} is yours",
                       "#{lot.owner.team_name} got #{lot.player.name} for #{Ctl::Squad.crore(lot.price)}. Squad #{count}/#{Ctl::SQUAD_MAX}, #{Ctl::Squad.crore(lot.owner.remaining)} left.")
    end

    def lakh = (params[:price].to_d * 100).to_i

    def auctioneer!
      head :forbidden unless current_ctl_user.admin?
    end

    def act
      Ctl::State.broadcast(current_pool, yield)
      head :no_content
    rescue Ctl::Lot::Error, ActiveRecord::RecordNotFound, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
      render json: { error: e.message }, status: :unprocessable_entity
    end
  end
end
