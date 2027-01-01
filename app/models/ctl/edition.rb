module Ctl
  # A printed Patel Times. It stays exactly as printed, so old weeks can be read all season.
  # It is printed again only if the points behind it are corrected.
  class Edition < ApplicationRecord
    # prints any missing or corrected week and returns the pool's papers, oldest first
    def self.sync!(pool)
      matches = Ctl::Match.order(:played_at).to_a
      weeks = Ctl::Times.weeks(matches)
      owners = pool.owners.pluck(:id)
      sums = Ctl::MatchPoint.where(ctl_user_id: owners).group(:match_id).pluck(:match_id, Arel.sql('COUNT(*)'), Arel.sql('SUM(points)'))
      sums = sums.to_h { |id, count, points| [id, [count, points.to_f.round(2)]] }
      # no paper for a week in which these teams had nothing on the scorecard (say, after an auction reset)
      played = matches.select { sums.key?(_1.match_id) }.map { Ctl::Times.week_of(_1) }
      weeks &= played
      have = where(pool_id: pool.id).index_by(&:week)

      weeks.each.with_index(1) do |week, number|
        upto = matches.select { Ctl::Times.week_of(_1) <= week }.map(&:match_id)
        stamp = Digest::MD5.hexdigest([number, upto.map { [_1, sums[_1]] }].to_json)
        paper = have[week] || new(pool_id: pool.id, week: week)
        next if paper.stamp == stamp

        paper.update!(number: number, stamp: stamp, data: Ctl::Times.new(pool, week, matches: matches).data)
      rescue ActiveRecord::RecordNotUnique
        next # someone else printed it at the same moment
      end
      where(pool_id: pool.id).where.not(week: weeks).delete_all
      where(pool_id: pool.id).order(:week).to_a
    end

    def self.print_all = Ctl::Pool.find_each { sync!(_1) }

    def paper = data.deep_symbolize_keys
  end
end
