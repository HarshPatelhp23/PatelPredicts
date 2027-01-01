module Ctl
  # Stands in for Redis on a server that has none (Render's free plan). It keeps the
  # cricket API's saved answers and monthly call count in the ctl_settings table,
  # with the few Redis commands Ctl::Cricbuzz uses.
  class ApiStore
    def get(key)
      value = Ctl::Setting.find_by(key: key)&.value
      value && !expired?(value) ? value['v'] : nil
    end

    def set(key, value, ex: nil, px: nil, nx: false)
      return false if nx && get(key)

      seconds = ex || (px && px / 1000.0)
      Ctl::Setting.write(key, 'v' => value.to_s, 'until' => seconds && (Time.now.to_f + seconds))
      true
    end

    def incr(key)
      count = get(key).to_i + 1
      set(key, count)
      count
    end

    def expire(key, seconds)
      value = get(key)
      set(key, value, ex: seconds) if value
    end

    def del(key) = Ctl::Setting.where(key: key).delete_all

    private

    def expired?(value) = value['until'].present? && value['until'] < Time.now.to_f
  end
end
