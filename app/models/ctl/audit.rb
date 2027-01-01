module Ctl
  # What the admin changed by hand. Every owner can read it on the Points page.
  module Audit
    def self.all = Ctl::Setting.read('audit')['list'].to_a

    # entries of one pool and the ones that touch everybody. Admin-only ones never reach owners.
    def self.for(pool, admin: false) = all.select { (_1['pool'].nil? || _1['pool'] == pool&.id) && (admin || !_1['admin']) }

    def self.add(text, by:, pool: nil, admin: false)
      list = all.unshift('at' => Time.current.iso8601, 'by' => by, 'text' => text, 'pool' => pool&.id, 'admin' => admin)
      Ctl::Setting.write('audit', 'list' => list.first(200))
    end
  end
end
