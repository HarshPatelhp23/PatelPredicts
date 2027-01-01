module Ctl
  class RoomController < ApplicationController
    protect_from_forgery with: :exception
    before_action :authenticate_ctl_user!
    before_action :auctioneer!, except: %i[show photo]
    layout 'ctl'

    def show
      @state = Ctl::State.call
    end

    def photo
      if current_ctl_user.update(photo: params.require(:photo))
        Ctl::State.broadcast
        redirect_to ctl_root_path
      else
        redirect_to ctl_root_path, alert: current_ctl_user.errors.full_messages.to_sentence
      end
    end

    def spin = act { { type: 'spin' }.merge(Ctl::Lot.spin!) }

    def sell
      act do
        lot = Ctl::Lot.find_by!(status: 'live')
        lot.sell!(Ctl::User.owners.find(params[:owner_id]), lakh, params[:rtm] == '1')
        { type: 'sold', name: lot.player.name, team: lot.owner.team_name, price: lot.price, rtm: lot.rtm }
      end
    end

    def unsold
      act do
        Ctl::Lot.find_by!(status: 'live').update!(status: 'unsold')
        nil
      end
    end

    def undo
      act do
        Ctl::Lot.where(status: 'sold').order(:updated_at).last&.undo!
        nil
      end
    end

    # Rule 02: the 10th franchise costs the average of the first nine
    def franchise
      act do
        owner = Ctl::User.owners.find(params[:owner_id])
        code = params[:code]
        taken = owner.franchise || Ctl::User.exists?(franchise: code)
        raise Ctl::Lot::Error, 'Franchise or owner already assigned' if taken || !Ctl::FRANCHISES.key?(code)

        done = Ctl::User.owners.where.not(franchise: nil)
        price = done.count == 9 ? (done.sum(:franchise_price) / 9.0).round : lakh
        raise Ctl::Lot::Error, 'A franchise starts at ₹1 Cr and must fit the purse' unless price >= 100 && price <= owner.remaining

        owner.update!(franchise: code, franchise_price: price)
        { type: 'franchise', name: Ctl::FRANCHISES[code], team: owner.team_name, price: price, logo: Ctl::State.logo(code) }
      end
    end

    private

    def lakh = (params[:price].to_d * 100).to_i

    def auctioneer!
      head :forbidden unless current_ctl_user.admin?
    end

    def act
      Ctl::State.broadcast(yield)
      head :no_content
    rescue Ctl::Lot::Error, ActiveRecord::RecordNotFound, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
      render json: { error: e.message }, status: :unprocessable_entity
    end
  end
end
