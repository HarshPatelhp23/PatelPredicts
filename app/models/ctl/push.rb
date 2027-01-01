require 'net/http'

module Ctl
  # Web Push (RFC 8291 encryption, RFC 8292 VAPID) using only OpenSSL, so it needs no gem or account.
  # The server key pair is created on first use and kept in ctl_settings.
  module Push
    # only real browser push services, so a forged subscription cannot make the server call other sites
    HOSTS = %w[fcm.googleapis.com push.services.mozilla.com push.apple.com notify.windows.com].freeze

    @threads = []
    class << self
      attr_accessor :inline # send in the same thread (tests)
    end

    def self.allowed?(endpoint)
      uri = URI.parse(endpoint.to_s)
      uri.is_a?(URI::HTTPS) && HOSTS.any? { uri.host == _1 || uri.host.to_s.end_with?(".#{_1}") }
    rescue URI::InvalidURIError
      false
    end

    def self.b64(bytes) = Base64.urlsafe_encode64(bytes, padding: false)
    def self.unb64(text) = Base64.urlsafe_decode64(text.to_s + '=' * (-text.to_s.length % 4))

    def self.keys
      saved = Ctl::Setting.read('vapid')
      return saved if saved['private']

      key = OpenSSL::PKey::EC.generate('prime256v1')
      Ctl::Setting.write('vapid', 'public' => b64(key.public_key.to_octet_string(:uncompressed)),
                                  'private' => b64(key.private_key.to_s(2).rjust(32, "\x00".b))).value
    end

    def self.public_key = keys['public']

    # send to everyone on these teams: the owner and all partners
    def self.notify(team_ids, title, body, path: '/ctl')
      ids = Array(team_ids)
      subs = Ctl::PushSubscription.where(ctl_user_id: Ctl::User.where(id: ids).or(Ctl::User.where(team_id: ids)).select(:id)).to_a
      deliver(subs, { title: title, body: body, path: path })
    rescue StandardError => e
      Rails.logger.error("[ctl push] #{e.class}: #{e.message}") # a notification must never break a sale or scoring
    end

    def self.deliver(subs, message)
      return if subs.empty?

      pair = keys
      payload = message.to_json
      work = -> { subs.each { send_one(_1, payload, pair) } }
      return work.call if inline

      @threads.reject! { !_1.alive? }
      @threads << Thread.new { Rails.application.executor.wrap(&work) }
    end

    # rake tasks would otherwise exit before the messages have gone
    at_exit { @threads.each { _1.join(15) } }

    def self.send_one(sub, payload, pair)
      response = post(sub.endpoint, encrypt(payload, sub.p256dh, sub.auth), authorization(sub.endpoint, pair))
      sub.destroy if [404, 410].include?(response.code.to_i) # the phone turned notifications off
      Rails.logger.warn("[ctl push] #{response.code} #{response.body.to_s[0, 200]}") if response.code.to_i >= 300
    rescue StandardError => e
      Rails.logger.error("[ctl push] #{e.class}: #{e.message}")
    end

    def self.post(endpoint, body, auth)
      uri = URI.parse(endpoint)
      request = Net::HTTP::Post.new(uri)
      { 'TTL' => '86400', 'Urgency' => 'high', 'Content-Encoding' => 'aes128gcm',
        'Content-Type' => 'application/octet-stream', 'Authorization' => auth }.each { request[_1] = _2 }
      request.body = body
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 10) { _1.request(request) }
    end

    def self.hkdf(ikm, salt, info, length) = OpenSSL::KDF.hkdf(ikm, salt: salt, info: info, length: length, hash: 'SHA256')

    def self.encrypt(text, p256dh, auth)
      client = unb64(p256dh)
      server = OpenSSL::PKey::EC.generate('prime256v1')
      server_public = server.public_key.to_octet_string(:uncompressed)
      shared = server.dh_compute_key(OpenSSL::PKey::EC::Point.new(server.group, OpenSSL::BN.new(client, 2)))
      ikm = hkdf(shared, unb64(auth), "WebPush: info\x00".b + client + server_public, 32)
      salt = OpenSSL::Random.random_bytes(16)

      cipher = OpenSSL::Cipher.new('aes-128-gcm').encrypt
      cipher.key = hkdf(ikm, salt, "Content-Encoding: aes128gcm\x00".b, 16)
      cipher.iv = hkdf(ikm, salt, "Content-Encoding: nonce\x00".b, 12)
      sealed = cipher.update(text.b + "\x02".b) + cipher.final + cipher.auth_tag

      salt + [4096, server_public.bytesize].pack('NC') + server_public + sealed
    end

    def self.authorization(endpoint, pair)
      uri = URI.parse(endpoint)
      subject = ENV['CTL_PUSH_CONTACT'].presence || 'mailto:admin@patel-predicts.app'
      input = [{ typ: 'JWT', alg: 'ES256' }, { aud: "#{uri.scheme}://#{uri.host}", exp: Time.now.to_i + 43_200, sub: subject }]
              .map { b64(_1.to_json) }.join('.')
      der = signing_key(pair).sign(OpenSSL::Digest.new('SHA256'), input)
      signature = OpenSSL::ASN1.decode(der).value.map { _1.value.to_s(2).rjust(32, "\x00".b) }.join
      "vapid t=#{input}.#{b64(signature)}, k=#{pair['public']}"
    end

    # OpenSSL 3 keys cannot be edited, so the key is rebuilt from its DER form
    def self.signing_key(pair)
      der = OpenSSL::ASN1::Sequence([
        OpenSSL::ASN1::Integer(1),
        OpenSSL::ASN1::OctetString(unb64(pair['private'])),
        OpenSSL::ASN1::ASN1Data.new([OpenSSL::ASN1::ObjectId('prime256v1')], 0, :CONTEXT_SPECIFIC),
        OpenSSL::ASN1::ASN1Data.new([OpenSSL::ASN1::BitString(unb64(pair['public']))], 1, :CONTEXT_SPECIFIC)
      ]).to_der
      OpenSSL::PKey::EC.new(der)
    end
  end
end
