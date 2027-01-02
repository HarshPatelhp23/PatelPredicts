module Ctl
  class User < ApplicationRecord
    devise :database_authenticatable, :registerable, :rememberable, :validatable
    has_many :lots, class_name: 'Ctl::Lot', foreign_key: :ctl_user_id
    has_many :passkeys, class_name: 'Ctl::Passkey', foreign_key: :ctl_user_id, dependent: :destroy
    has_one_attached :photo
    belongs_to :pool, class_name: 'Ctl::Pool', optional: true # owners only; partners use their owner's
    # owner: holds the team's seat. partner: another login for the same team. admin: runs the league without a team.
    # An owner or partner can run the league too: that is the is_admin tick.
    ROLES = %w[owner partner admin].freeze
    belongs_to :captain, class_name: 'Ctl::User', foreign_key: :team_id, optional: true
    has_many :partners, class_name: 'Ctl::User', foreign_key: :team_id
    has_many :push_subscriptions, class_name: 'Ctl::PushSubscription', foreign_key: :ctl_user_id, dependent: :delete_all
    attr_accessor :team_code

    before_validation :join_team, if: -> { team_code.present? }
    before_validation { self.team_id = nil unless partner? }
    # picking a pool for an admin-only account gives it a team; it stays an admin
    before_validation { self.role = 'owner' if role == 'admin' && pool_id.present? && will_save_change_to_pool_id? }
    before_validation { self.is_admin = true if persisted? && role_in_database == 'admin' && role != 'admin' }
    # a partner is already in the owner's pool, so picking that same pool is fine and needs no storing
    before_validation { self.pool_id = nil if partner? && pool_id && pool_id == captain&.pool_id }
    before_validation { self.pool_id = nil unless owner? || (partner? && will_save_change_to_pool_id?) }
    validates :name, :team_name, presence: true
    validates :role, inclusion: { in: ROLES }
    validates :photo, presence: true, on: :create, if: -> { owner? && team_code.blank? }
    validate :small_image
    validate :partner_follows_owner, if: :partner?
    validate :keeps_an_admin, on: :update
    validate :seat_free, if: -> { owner? && team_code.blank? && (new_record? || will_save_change_to_role?) }
    validate :fits_pool, if: -> { owner? && (will_save_change_to_pool_id? || will_save_change_to_franchise?) }
    validate :free_to_move, if: -> { persisted? && will_save_change_to_pool_id? }
    validate :partner_has_team, if: :partner?
    scope :owners, -> { where(role: 'owner').order(:id) }

    def admin? = role == 'admin' || is_admin?
    scope :admins, -> { where(role: 'admin').or(where(is_admin: true)) }
    def owner? = role == 'owner'
    def partner? = role == 'partner'

    # the record that holds the squad, purse, XI and points for this person
    def team = partner? ? captain : self

    def members = [self, *partners.order(:id)]

    # goes into the invite link partners tap. A new version cancels every earlier link.
    def invite_code
      seed = invite_version.zero? ? "ctl-team-#{id}" : "ctl-team-#{id}-#{invite_version}"
      OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, seed)[0, 8].upcase
    end

    def new_invite! = update_columns(invite_version: invite_version + 1)

    def self.by_invite_code(code) = owners.find { ActiveSupport::SecurityUtils.secure_compare(_1.invite_code, code.to_s.strip.upcase) }

    def remaining = Ctl::PURSE - franchise_price - lots.where(status: 'sold').sum(:price)

    private

    def join_team
      self.team_name = team_name.presence || 'Partner'
      found = Ctl::User.by_invite_code(team_code)
      return errors.add(:base, 'That invite link or code no longer works. Ask your partner to send a new one.') unless found

      self.role = 'partner'
      self.team_id = found.id
      self.team_name = found.team_name
    end

    def partner_follows_owner
      errors.add(:base, 'Partners are in their owner’s pool. Change the owner’s pool instead.') if pool_id.present?
    end

    def keeps_an_admin
      was = role_in_database == 'admin' || is_admin_in_database
      return unless was && !admin?

      errors.add(:base, 'This is the only admin. Make someone else an admin first.') unless Ctl::User.admins.where.not(id: id).exists?
    end

    def partner_has_team
      errors.add(:base, 'Pick the team this partner belongs to') unless captain&.owner?
    end

    def small_image
      return unless photo.attached?

      ok = %w[image/jpeg image/png image/webp].include?(photo.content_type) && photo.byte_size <= 5.megabytes
      errors.add(:photo, 'must be a JPG, PNG or WebP under 5 MB') unless ok
    end

    def seat_free
      errors.add(:base, "All #{Ctl::Pool.seats} owner seats are taken. Ask the admin.") if Ctl::User.owners.where.not(id: id).count >= Ctl::Pool.seats
    end

    def fits_pool
      return unless pool

      others = pool.owners.where.not(id: id)
      errors.add(:base, "#{pool.name} already has #{Ctl::Pool::SIZE} teams") if will_save_change_to_pool_id? && others.count >= Ctl::Pool::SIZE
      errors.add(:franchise, "is already taken by another team in #{pool.name}") if franchise.present? && others.where(franchise: franchise).exists?
    end

    # squads, franchises and points belong to the auction of the pool they were won in
    def free_to_move
      held = franchise.present? || lots.where(status: 'sold').exists? ||
             Ctl::MatchPoint.where(ctl_user_id: id).where.not('match_id LIKE ?', 'ADJ-%').exists?
      return unless held && pool_id_was

      errors.add(:base, "#{team_name} has a franchise, players or match points in its pool. Release them (and recalculate) before moving it.")
    end
  end
end
