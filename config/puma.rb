# frozen_string_literal: true

# Puma can serve each request in a thread from an internal thread pool.
# The `threads` method setting takes two numbers: a minimum and maximum.
# Any libraries that use thread pools should be configured to match
# the maximum value specified for Puma. Default is set to 5 threads for minimum
# and maximum; this matches the default thread size of Active Record.
#
max_threads_count = ENV.fetch('RAILS_MAX_THREADS', 5)
min_threads_count = ENV.fetch('RAILS_MIN_THREADS') { max_threads_count }
threads min_threads_count, max_threads_count

# Specifies the `worker_timeout` threshold that Puma will use to wait before
# terminating a worker in development environments.
#
worker_timeout 3600 if ENV.fetch('RAILS_ENV', 'development') == 'development'

# Specifies the `port` that Puma will listen on to receive requests; default is 3000.
#
port ENV.fetch('PORT', 3000)

# Specifies the `environment` that Puma will run in.
#
environment ENV.fetch('RAILS_ENV', 'development')

# Specifies the `pidfile` that Puma will use.
pidfile ENV.fetch('PIDFILE', 'tmp/pids/server.pid')

# One process by default: a 512 MB server (Render's free plan) cannot hold several copies of the app.
# On a bigger server, set WEB_CONCURRENCY to 2 or more.
# Without Redis the live auction only reaches people connected to the same process.
# (Puma reads this file before the app loads, so it checks REDIS_URL itself.)
redis = ENV['REDIS_URL'].to_s
no_redis = ENV['RAILS_ENV'] == 'production' && (redis.empty? || redis.match?(/localhost|127\.0\.0\.1/))
worker_count = no_redis ? 1 : ENV.fetch('WEB_CONCURRENCY', 1).to_i
if worker_count > 1
  workers worker_count
  preload_app!
end

# Allow puma to be restarted by `bin/rails restart` command.
plugin :tmp_restart
