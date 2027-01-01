module Ctl
  class Setting < ApplicationRecord
    def self.read(key) = find_by(key: key)&.value || {}

    def self.write(key, value) = find_or_initialize_by(key: key).tap { _1.update!(value: value) }
  end
end
