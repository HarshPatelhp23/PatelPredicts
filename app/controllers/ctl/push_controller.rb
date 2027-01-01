module Ctl
  class PushController < ApplicationController
    protect_from_forgery with: :exception
    before_action :authenticate_ctl_user!

    def create
      sub = Ctl::PushSubscription.find_or_initialize_by(endpoint: params.require(:endpoint))
      sub.update!(ctl_user_id: current_ctl_user.id, p256dh: params.require(:p256dh), auth: params.require(:auth))
      head :created
    rescue ActiveRecord::RecordInvalid => e
      render json: { error: e.record.errors.full_messages.to_sentence }, status: :unprocessable_entity
    end

    def test
      subs = current_ctl_user.push_subscriptions.to_a
      return render(json: { error: 'Turn notifications on first' }, status: :unprocessable_entity) if subs.empty?

      Ctl::Push.deliver(subs, { title: 'Howzat! 🏏', body: 'Notifications are working on this device.', path: '/ctl' })
      head :no_content
    end
  end
end
