module Spl
  class AuctionFloorController < ApplicationController
    before_action :require_auctioneer!, except: :show
    rescue_from(Spl::AuctionFloor::Refused) { |e| render json: { error: e.message }, status: :unprocessable_entity }
    rescue_from(ActiveRecord::RecordInvalid) { |e| render json: { error: e.message }, status: :unprocessable_entity }

    def show = render(json: floor.state)

    def spin = done { floor.spin! }
    def pick = done { floor.pick!(params[:player_id]) }
    def cancel = done { floor.cancel! }
    def unsold = done { floor.pass! }
    def requeue = done { floor.requeue!(params[:player_id]) }
    def undo = done { floor.undo! }

    def sell
      done { floor.sell!(params[:team_id], params[:amount], params[:unit], override: params[:override].to_s == '1') }
    end

    private

    def floor = @floor ||= Spl::AuctionFloor.instance

    def done
      yield
      render json: floor.reload.state
    end

    def require_auctioneer!
      render json: { error: 'Only the auction admin can do that.' }, status: :forbidden unless spl_auctioneer?
    end
  end
end
