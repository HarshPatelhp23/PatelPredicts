# frozen_string_literal: true

AdminUser.create!(
	email: 'admin@example.com' || Rails.application.credentials.dig(:admin_user, :email), 
	password: 'password' || Rails.application.credentials.dig(:admin_user, :password), 
	password_confirmation: 'password' || Rails.application.credentials.dig(:admin_user, :password)
)