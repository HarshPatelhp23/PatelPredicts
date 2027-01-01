module Ctl
  class RaceController < ApplicationController
    protect_from_forgery with: :exception
    before_action :authenticate_ctl_user!
    before_action :require_pool!
    layout 'ctl'
    helper CtlHelper
    TRAIL = 8 # matches shown in each team's little graph

    def show
      owners = current_pool.owners.with_attached_photo.to_a
      matches = Ctl::Match.order(:played_at).pluck(:match_id)
      rows = Ctl::MatchPoint.where(ctl_user_id: owners.map(&:id), counted: true).group(:ctl_user_id, :match_id).sum(:points)
      scores = owners.to_h { |o| [o.id, matches.map { rows.fetch([o.id, _1], 0) }] }
      extra = owners.to_h { |o| [o.id, rows.sum { |(owner, match), points| owner == o.id && !matches.include?(match) ? points : 0 }] }
      @played = matches.size
      @total = [Ctl::Fixture.count.nonzero? || 74, @played].max
      @latest = Ctl::Match.order(:played_at).last
      return @teams = [] if owners.empty? || @played.zero?

      race = Ctl::Race.new(scores, total: @total, extra: extra)
      stamp = [current_pool.id, @total, scores, extra].hash
      trail = Rails.cache.fetch(['ctl-race', stamp]) { ([@played - TRAIL, 0].max..@played).map { race.after(_1) } }
      @teams = owners.map do |o|
        now = trail.last[o.id]
        was = trail[-2][o.id]
        { owner: o, top: now[:top], first: now[:first], change: now[:top] - was[:top],
          trail: trail.map { _1[o.id][:top] }, points: scores[o.id].sum + extra[o.id] }
      end.sort_by { [-_1[:top], -_1[:first], -_1[:points]] }
    end
  end
end
