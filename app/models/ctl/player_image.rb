module Ctl
  # Finds a player's photo in app/assets/images even when the spelling differs slightly
  module PlayerImage
    DIR = 'app/assets/images'.freeze

    def self.files(root = Rails.root)
      Dir.children(root.join(DIR)).grep(/\.(jpe?g|png|webp)\z/i)
         .reject { File.basename(_1, '.*').match?(/\A([A-Z]{2,4}|[a-z]{2,4}|.*_.*)\z/) }
    end

    def self.index
      return build(files) if Rails.env.development? # new photos show up without a restart

      @index ||= build(files)
    end

    def self.build(names) = names.to_h { [key(File.basename(_1, '.*')), _1] }
    def self.key(name) = name.to_s.downcase.gsub(/[^a-z]/, '')

    def self.find(name, index = self.index)
      wanted = key(name)
      return index[wanted] if index[wanted]

      close(name, wanted, index) || initials(name, index)
    end

    # one or two letters out (Spancer Johson), only if exactly one file is that close
    def self.close(name, wanted, index)
      return if wanted.length < 8

      max = wanted.length < 12 ? 1 : 2
      scored = index.keys.filter_map do |k|
        next if (k.length - wanted.length).abs > max

        d = DidYouMean::Levenshtein.distance(wanted, k)
        [d, k] if d <= max && File.basename(index[k], '.*')[0].casecmp?(name[0])
      end
      best = scored.min_by(&:first)
      index[best.last] if best && scored.count { _1.first == best.first } == 1
    end

    # "AM Ghazanfar" and "Allah Ghazanfar": same surname, and one side uses initials
    def self.initials(name, index)
      first, *rest = name.split
      return if rest.empty?

      hits = index.values.select do |file|
        other, *tail = File.basename(file, '.*').split
        tail.last&.casecmp?(rest.last) && other[0].casecmp?(first[0]) &&
          [first, other].any? { _1.length <= 2 && _1 == _1.upcase }
      end
      hits.first if hits.size == 1
    end
  end
end
