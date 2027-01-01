# frozen_string_literal: true

ActiveAdmin.register AuctionPlayer do
  permit_params :name, :batting, :bowling, :sold, :points, :base_price, :note, :order, :category, :captain, :trophies_won

  scope :all, default: true
  scope :captains

  member_action :toggle_captain, method: :put do
    resource.captain = !resource.captain
    if resource.save
      redirect_back fallback_location: admin_auction_players_path, notice: "#{resource.name} is #{resource.captain? ? 'now' : 'no longer'} a captain"
    else
      redirect_back fallback_location: admin_auction_players_path, alert: resource.errors.full_messages.to_sentence
    end
  end

  action_item :rate, only: :index do
    link_to 'Rate from season data', rate_admin_auction_players_path, method: :post,
                                                                     data: { confirm: 'Replace batting and bowling with ratings worked out from the SPL season files?' }
  end

  collection_action :rate, method: :post do
    done = Spl::Rating.apply!
    message = "Rated #{done[:rated].size} players."
    message += " Not in any season file, left as they were: #{done[:unknown].join(', ')}." if done[:unknown].any?
    message = 'No season files found in lib/spl_data.' if done[:cards].empty?
    redirect_to admin_auction_players_path, notice: message
  end


  index do
    selectable_column
    id_column
    column :name
    column :batting
    column :bowling
    column :sold
    column :points
    column :category
    column('Captain') do |player|
      link_to(player.captain? ? 'Captain 👑 (remove)' : 'Make captain', toggle_captain_admin_auction_player_path(player), method: :put)
    end
    actions
  end


  form do |f|
    f.inputs "Player Details" do
      f.input :name
      f.input :batting
      f.input :bowling
      f.input :points
      f.input :captain, as: :boolean, label: "Captain (#{AuctionPlayer::MAX_CAPTAINS} at most)"
      f.input :category, as: :select, collection: AuctionPlayer.categories.map { |key, value| [key.humanize, key] }
      f.input :base_price
      f.input :order
      f.input :trophies_won
      f.input :note
      
      # Custom checkbox with explicit values
      f.input :sold, as: :select, 
              collection: [["No", false], ["Yes", true]], 
              include_blank: false,
              label: "Sold Status"
    end
    f.actions
  end
end
