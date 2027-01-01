module Ctl
  PURSE = 12_000 # lakh
  FRANCHISES = {
    'CSK' => 'Chennai Super Kings', 'MI' => 'Mumbai Indians', 'RCB' => 'Royal Challengers Bengaluru',
    'KKR' => 'Kolkata Knight Riders', 'SRH' => 'Sunrisers Hyderabad', 'RR' => 'Rajasthan Royals',
    'DC' => 'Delhi Capitals', 'PBKS' => 'Punjab Kings', 'GT' => 'Gujarat Titans', 'LSG' => 'Lucknow Super Giants'
  }.freeze

  def self.table_name_prefix = 'ctl_'
end
