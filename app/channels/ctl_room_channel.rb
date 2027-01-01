class CtlRoomChannel < ApplicationCable::Channel
  def subscribed
    return reject unless connection.send(:env)['warden']&.user(:ctl_user)

    stream_from 'ctl_room'
    transmit(Ctl::State.call) # also resyncs after a reconnect
  end
end
