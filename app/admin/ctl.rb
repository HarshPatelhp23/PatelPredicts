# CTL control centre. Filters stay off, so no ransack allow-lists are needed.
refresh = proc { after_action(only: %i[create update destroy]) { Ctl::State.broadcast_all } }

ActiveAdmin.register Ctl::Pool do
  menu parent: 'CTL', label: 'Pools'
  config.filters = false
  permit_params :name
  controller do
    instance_eval(&refresh)
    def destroy
      return redirect_to(collection_path, notice: 'Pool deleted') if resource.destroy

      redirect_to collection_path, alert: resource.errors.full_messages.to_sentence
    end
  end
  index do
    id_column
    column :name
    column(:teams) { _1.owners.map(&:team_name).join(', ') }
    actions
  end
  show do
    attributes_table(:name)
    panel('Teams') { table_for(resource.owners) { column :team_name; column :name; column :email } }
  end
  form do |f|
    f.inputs { f.input :name, hint: 'Up to 10 teams per pool. Assign them under CTL > Owners.' }
    f.actions
  end
end

ActiveAdmin.register Ctl::User do
  menu parent: 'CTL', label: 'Owners'
  config.filters = false
  permit_params :name, :team_name, :email, :password, :franchise, :franchise_price, :rtm_used, :role, :photo, :team_id, :pool_id, :is_admin
  controller do
    instance_eval(&refresh)
    def update
      params[:ctl_user].delete(:password) if params[:ctl_user][:password].blank?
      super
    end
  end
  index { selectable_column; id_column; column(:pool) { _1.team&.pool&.name }; %i[name team_name email role is_admin franchise franchise_price rtm_used].each { column _1 }; actions }
  show { attributes_table { row(:pool) { _1.team&.pool&.name }; %i[name team_name email role is_admin franchise franchise_price rtm_used].each { row _1 } } }
  form do |f|
    # without this, reasons that are not about one field (pool rules, admin rules) are never shown
    f.semantic_errors(*f.object.errors.attribute_names)
    f.inputs do
      f.input :name
      f.input :team_name
      partner = f.object.partner?
      f.input :pool_id, as: :select, collection: Ctl::Pool.order(:id).map { [_1.name, _1.id] }, include_blank: 'No pool',
                        selected: f.object.team&.pool_id, input_html: { disabled: partner },
                        hint: partner ? 'Partners share their owner’s pool. To change it, edit the owner.' : 'Owners only (choosing one for an admin gives them a team). A team with players or a franchise cannot be moved.'
      f.input :email
      f.input :password
      f.input :photo, as: :file
      f.input :franchise, as: :select, collection: Ctl::FRANCHISES.invert
      f.input :franchise_price, hint: 'In lakh (100 = ₹1 Cr)'
      f.input :rtm_used
      f.input :role, as: :select, collection: Ctl::User::ROLES, include_blank: false, hint: 'For an owner who also runs the league, keep “owner” and tick Is admin'
      f.input :is_admin, as: :boolean, label: 'Is admin (can run the auction and the admin desk)'
      f.input :team_id, as: :select, collection: Ctl::User.owners.map { [_1.team_name, _1.id] }, hint: 'Partners only: the team they belong to'
    end
    f.actions
  end
end

ActiveAdmin.register Ctl::Player do
  menu parent: 'CTL', label: 'Players'
  config.filters = false
  permit_params :name, :team_name, :role, :foreigner, :cricbuzz_player_id
  controller { instance_eval(&refresh) }
  sidebar('Importing players') { para 'Run in a terminal: CTL_SERIES_ID=<id> bin/rails ctl:import_players' }
end

ActiveAdmin.register Ctl::Lot do
  menu parent: 'CTL', label: 'Auction lots'
  config.filters = false
  actions :all, except: %i[new create]
  permit_params :status, :ctl_user_id, :price, :rtm
  controller do
    instance_eval(&refresh)
    def destroy
      resource.undo! # also returns a used RTM
      redirect_to collection_path, notice: 'Lot removed'
    end
  end
  form do |f|
    f.inputs do
      f.input :status, as: :select, collection: %w[live sold unsold], include_blank: false
      f.input :ctl_user_id, as: :select, collection: Ctl::User.owners.map { [_1.team_name, _1.id] }
      f.input :price, hint: 'In lakh. Purse and squad limits are not re-checked here.'
      f.input :rtm
    end
    f.actions
  end
end

ActiveAdmin.register Ctl::Lineup do
  menu parent: 'CTL', label: 'Playing XIs'
  config.filters = false
  actions :index, :show, :destroy
end

ActiveAdmin.register Ctl::MatchPoint do
  menu parent: 'CTL', label: 'Match points'
  config.filters = false
  permit_params :ctl_user_id, :player_id, :match_id, :title, :points, :counted
  action_item(:score, only: :index) { link_to 'Score finished matches', score_admin_ctl_match_points_path, method: :post }
  collection_action :score, method: :post do
    redirect_to collection_path, notice: "Scored #{Ctl::Scorer.run} match(es)"
  rescue StandardError => e
    redirect_to collection_path, alert: e.message
  end
  form do |f|
    f.inputs do
      f.input :ctl_user_id, as: :select, collection: Ctl::User.owners.map { [_1.team_name, _1.id] }
      f.input :player_id, as: :select, collection: Ctl::Player.order(:name).pluck(:name, :id)
      f.input :match_id
      f.input :title
      f.input :points
      f.input :counted
    end
    f.actions
  end
end

ActiveAdmin.register Ctl::LineupLog do
  menu parent: 'CTL', label: 'XI submission log'
  config.filters = false
  actions :index
  index do
    column(:owner) { _1.owner&.team_name }
    column :week_start
    column :action
    column(:at) { _1.created_at.strftime('%a %-d %b, %-l:%M:%S %p') }
  end
end

ActiveAdmin.register_page 'Ctl Scoring' do
  menu parent: 'CTL', label: 'Scoring rules'

  content title: 'CTL scoring rules' do
    render partial: 'admin/ctl_scoring/form'
  end

  page_action :save, method: :post do
    redirect_to admin_ctl_scoring_path, notice: Ctl::Rules.apply(params, by: current_admin_user&.email.to_s)
  rescue Ctl::Rules::Invalid => e
    redirect_to admin_ctl_scoring_path, alert: e.message
  end
end
