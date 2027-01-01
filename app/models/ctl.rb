module Ctl
  PURSE = 12_000 # lakh
  SQUAD_MIN = 18
  SQUAD_MAX = 25
  OVERSEAS_MAX = 8
  BASE_PRICE = 20 # lakh: the lowest base price, kept aside for every player still needed
  FRANCHISES = {
    'CSK' => 'Chennai Super Kings', 'MI' => 'Mumbai Indians', 'RCB' => 'Royal Challengers Bengaluru',
    'KKR' => 'Kolkata Knight Riders', 'SRH' => 'Sunrisers Hyderabad', 'RR' => 'Rajasthan Royals',
    'DC' => 'Delhi Capitals', 'PBKS' => 'Punjab Kings', 'GT' => 'Gujarat Titans', 'LSG' => 'Lucknow Super Giants'
  }.freeze

  ROLE_ORDER = %w[wicket_keeper batsman all_rounder bowler].freeze

  def self.table_name_prefix = 'ctl_'
end
