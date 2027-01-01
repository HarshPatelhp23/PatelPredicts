module Ctl
  # A group of up to 10 teams with its own auction: the same player can be sold once in every pool.
  class Pool < ApplicationRecord
    SIZE = 10

    has_many :lots, class_name: 'Ctl::Lot'
    has_many :users, class_name: 'Ctl::User'

    before_validation { self.name = name.to_s.squish }
    validates :name, presence: true, length: { maximum: 30 }, uniqueness: { case_sensitive: false }
    before_destroy :must_be_empty, prepend: true

    def owners = Ctl::User.owners.where(pool_id: id)

    # owners who may sign up: ten seats for every pool the admin has made
    def self.seats = [count, 1].max * SIZE

    private

    def must_be_empty
      if users.exists? || lots.where(status: 'sold').exists?
        errors.add(:base, 'Move its teams and release its players before deleting this pool')
        throw :abort
      end
      Ctl::Lot.where(pool_id: id).delete_all # unsold and live rows only
      Ctl::Edition.where(pool_id: id).delete_all
      Ctl::Setting.where(key: "auctioneer:#{id}").delete_all
    end
  end
end
