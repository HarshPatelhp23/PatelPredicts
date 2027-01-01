module Ctl
  class TimesController < ApplicationController
    protect_from_forgery with: :exception
    before_action :authenticate_ctl_user!
    before_action :require_pool!
    layout 'ctl'
    helper CtlHelper

    def show
      @editions = Ctl::Edition.sync!(current_pool)
      at = @editions.index { _1.week.to_s == params[:week] } || (@editions.size - 1)
      return if @editions.empty?

      @edition = @editions[at]
      @older = @editions[at - 1] if at.positive?
      @newer = @editions[at + 1]
      @owners = current_pool.owners.with_attached_photo.index_by(&:id)
    end
  end
end
