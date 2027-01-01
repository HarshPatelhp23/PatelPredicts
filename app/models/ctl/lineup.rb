module Ctl
  # One XI per owner per week. Sent on Saturday or Sunday, it plays the following Monday to Sunday,
  # and keeps playing until the owner sends a new one.
  class Lineup < ApplicationRecord
    ZONE = 'Asia/Kolkata'.freeze
    belongs_to :owner, class_name: 'Ctl::User', foreign_key: :ctl_user_id
    MINIMUM = { 'wicket_keeper' => 1, 'batsman' => 2, 'all_rounder' => 1, 'bowler' => 3 }.freeze
    MAX_OVERSEAS = 4
    validates :week_start, presence: true
    validate :legal_eleven

    def self.now = Time.current.in_time_zone(ZONE)
    def self.week_of(time) = time.in_time_zone(ZONE).to_date.beginning_of_week(:monday)
    def self.weekend? = now.saturday? || now.sunday?
    # CTL_XI_OPEN=1 is for testing: it opens the window for the running week
    def self.open? = weekend? || ENV['CTL_XI_OPEN'] == '1'
    def self.target_week = weekend? || !open? ? week_of(now) + 7 : week_of(now)

    # the XI that scores for a match starting at this time
    def self.counting(owner_id, time)
      where(ctl_user_id: owner_id).where('week_start <= ? AND created_at < ?', week_of(time), time).order(:week_start).last
    end

    # the XI shown for a week (carried forward if none was sent)
    def self.for_week(owner_id, week) = where(ctl_user_id: owner_id).where('week_start <= ?', week).order(:week_start).last

    private

    def legal_eleven
      squad = owner.lots.where(status: 'sold').includes(:player).map(&:player)
      picked = squad.select { player_ids.include?(_1.id) }
      errors.add(:base, 'Pick exactly 11 different players from your squad') unless player_ids.size == 11 && picked.size == 11
      errors.add(:base, "At most #{MAX_OVERSEAS} overseas players") if picked.count(&:foreigner) > MAX_OVERSEAS
      MINIMUM.each do |role, min|
        errors.add(:base, "Pick at least #{min} #{role.humanize.downcase}") if picked.count { _1.role == role } < min
      end
    end
  end
end
