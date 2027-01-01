# frozen_string_literal: true

# The performance dashboard stores every request in Redis. The free Redis is small,
# so it stays off and closed on the live site.
if defined?(RailsPerformance) && Rails.env.production?
  RailsPerformance.setup do |config|
    config.enabled = false if config.respond_to?(:enabled=)
    config.verify_access_proc = proc { false } if config.respond_to?(:verify_access_proc=)
  end
end
