module Ctl
  # Cricbuzz Cricket on RapidAPI. The free plan is a small MONTHLY quota, so every answer
  # is cached (in Redis, or the database when there is none) and every real call is counted.
  module Cricbuzz
    HOST = 'cricbuzz-cricket.p.rapidapi.com'.freeze
    class LimitReached < StandardError; end
    class Error < StandardError; end

    def self.redis
      @redis ||= RedisSetup.available? ? Redis.new(url: ENV.fetch('REDIS_URL', 'redis://localhost:6379/1')) : Ctl::ApiStore.new
    end
    def self.limit = ENV.fetch('CTL_API_LIMIT', 200).to_i
    def self.month_key = "ctl:api:#{Time.now.utc.strftime('%Y-%m')}"
    def self.used = redis.get(month_key).to_i
    def self.usage = "#{used}/#{limit} API calls used this month"

    # fresh: true skips the cache (used when re-scoring a corrected match)
    def self.get(path, fresh: false)
      cache = "ctl:cache:#{path}"
      stored = !fresh && redis.get(cache)
      return JSON.parse(stored) if stored

      raise LimitReached, "Monthly API budget reached (#{usage})" if used >= limit

      res = request(path)
      (1..2).each do |attempt|
        break unless res.code == 429 && res.headers['x-ratelimit-requests-remaining'].to_s != '0'

        sleep 20 * attempt # too fast rather than out of quota: wait and try again
        res = request(path)
      end
      if res.code == 429
        left = res.headers['x-ratelimit-requests-remaining'] || 'unknown'
        reset = res.headers['x-ratelimit-requests-reset']
        wait = reset ? ", resets in #{(reset.to_i / 3600.0).ceil} hours" : ''
        raise LimitReached, "RapidAPI refused (429): #{res.body.to_s[0, 200]} [requests left: #{left}#{wait}]"
      end
      raise Error, 'RapidAPI rejected the key: check you are subscribed to Cricbuzz Cricket' if [401, 403].include?(res.code)
      raise Error, "Cricket API error #{res.code} on #{path}" unless res.success?
      raise Error, "The API sent an empty answer for #{path}" if res.body.blank?

      data = JSON.parse(res.body)
      redis.set(cache, res.body, ex: ttl(path))
      data
    end

    def self.request(path)
      sleep 0.1 until redis.set('ctl:api:lock', 1, nx: true, px: 1100) # at most 1 call a second
      redis.incr(month_key)
      redis.expire(month_key, 40 * 86_400)
      HTTParty.get("https://#{HOST}#{path}", headers: {
        'x-rapidapi-key' => ENV['RAPIDAPI_KEY'].presence || Rails.application.credentials.dig(:rapid_api, :key),
        'x-rapidapi-host' => HOST
      }, timeout: 30)
    end

    def self.ttl(path)
      return 30 * 86_400 if path.start_with?('/stats/')
      return 86_400 if path.include?('/squads')

      900
    end

    def self.series
      ENV['CTL_SERIES_ID'].presence || raise(Error, 'Set CTL_SERIES_ID (find it with: rake ctl:series)')
    end
  end
end
