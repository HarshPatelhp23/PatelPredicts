module Ctl
  class User < ApplicationRecord
    devise :database_authenticatable, :registerable, :rememberable, :validatable
    has_many :lots, class_name: 'Ctl::Lot', foreign_key: :ctl_user_id
    has_many :passkeys, class_name: 'Ctl::Passkey', foreign_key: :ctl_user_id, dependent: :destroy
    has_one_attached :photo
    ROLES = %w[owner admin].freeze
    validates :name, :team_name, presence: true
    validates :role, inclusion: { in: ROLES }
    validates :photo, presence: true, on: :create, unless: :admin?
    validate :small_image
    validate :ten_owners, unless: :admin?, if: -> { new_record? || will_save_change_to_role? }
    scope :owners, -> { where(role: 'owner').order(:id) }

    def admin? = role == 'admin'

    def remaining = Ctl::PURSE - franchise_price - lots.where(status: 'sold').sum(:price)

    private

    def small_image
      return unless photo.attached?

      ok = %w[image/jpeg image/png image/webp].include?(photo.content_type) && photo.byte_size <= 5.megabytes
      errors.add(:photo, 'must be a JPG, PNG or WebP under 5 MB') unless ok
    end

    def ten_owners
      errors.add(:base, 'All 10 owner seats are taken') if Ctl::User.owners.count >= 10
    end
  end
end
