# frozen_string_literal: true

AdminUser.find_or_create_by(
	email: 'admin@example.com' || Rails.application.credentials.dig(:admin_user, :email), 
	password: 'password' || Rails.application.credentials.dig(:admin_user, :password), 
	password_confirmation: 'password' || Rails.application.credentials.dig(:admin_user, :password)
)