class CtlRoomChannel < ApplicationCable::Channel
  def subscribed
    user = connection.send(:env)['warden']&.user(:ctl_user)
    return reject unless user

    # only the admin may pick which pool's room to watch
    pool = user.admin? ? Ctl::Pool.find_by(id: params[:pool]) : user.team&.pool
    return reject unless pool

    stream_from Ctl::State.stream(pool)
    transmit(Ctl::State.call(pool)) # also resyncs after a reconnect
  end
end
