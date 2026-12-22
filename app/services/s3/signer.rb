require "openssl"
require "digest"
require "time"

module S3
  # AWS Signature Version 4 (Authorization header, single-chunk payload) written
  # with the Ruby standard library only.
  #
  # Reference: https://docs.aws.amazon.com/AmazonS3/latest/developerguide/sig-v4-header-based-auth.html
  class Signer
    ALGORITHM = "AWS4-HMAC-SHA256"
    EMPTY_SHA256 = Digest::SHA256.hexdigest("")

    Result = Struct.new(:headers, :canonical_request, :string_to_sign, :signature, keyword_init: true)

    def initialize(access_key:, secret_key:, region:, service: "s3")
      @access_key = access_key
      @secret_key = secret_key
      @region = region
      @service = service
    end

    # path is the decoded path (e.g. "/bucket/key"); query is a decoded Hash.
    # Returns a Result whose headers contain everything to send on the wire.
    def sign(method:, host:, path:, query: {}, headers: {}, payload: "", now: Time.now.utc)
      amz_date = now.utc.strftime("%Y%m%dT%H%M%SZ")
      date = amz_date[0, 8]
      payload_hash = payload.to_s.empty? ? EMPTY_SHA256 : Digest::SHA256.hexdigest(payload.to_s)

      signable = {}
      headers.each { |name, value| signable[name.to_s.downcase] = normalize(value) }
      signable["host"] = normalize(host)
      signable["x-amz-content-sha256"] = payload_hash
      signable["x-amz-date"] = amz_date

      names = signable.keys.sort
      canonical_headers = names.map { |name| "#{name}:#{signable[name]}\n" }.join
      signed_headers = names.join(";")

      canonical_request = [
        method.to_s.upcase,
        canonical_uri(path),
        canonical_query(query),
        canonical_headers,
        signed_headers,
        payload_hash
      ].join("\n")

      scope = "#{date}/#{@region}/#{@service}/aws4_request"
      string_to_sign = [ALGORITHM, amz_date, scope, Digest::SHA256.hexdigest(canonical_request)].join("\n")
      signature = OpenSSL::HMAC.hexdigest("SHA256", signing_key(date), string_to_sign)

      authorization = "#{ALGORITHM} Credential=#{@access_key}/#{scope}," \
                      "SignedHeaders=#{signed_headers},Signature=#{signature}"

      Result.new(
        headers: signable.merge("authorization" => authorization),
        canonical_request: canonical_request,
        string_to_sign: string_to_sign,
        signature: signature
      )
    end

    private

    # HMAC("AWS4" + secret, date) -> region -> service -> "aws4_request"
    def signing_key(date)
      key = hmac("AWS4#{@secret_key}", date)
      key = hmac(key, @region)
      key = hmac(key, @service)
      hmac(key, "aws4_request")
    end

    def hmac(key, data)
      OpenSSL::HMAC.digest("SHA256", key, data)
    end

    def canonical_uri(path)
      path = path.to_s
      path = "/" if path.empty?
      path = "/#{path}" unless path.start_with?("/")
      uri_encode(path, encode_slash: false)
    end

    def canonical_query(query)
      query.map { |key, value| [uri_encode(key), uri_encode(value)] }
           .sort
           .map { |key, value| "#{key}=#{value}" }
           .join("&")
    end

    def normalize(value)
      value.to_s.strip.gsub(/\s+/, " ")
    end

    # UriEncode() from the S3 docs: unreserved characters stay, every other
    # byte becomes %XX with uppercase hex, "/" only stays in object key names.
    def uri_encode(value, encode_slash: true)
      value.to_s.b.each_byte.map do |byte|
        if unreserved?(byte) || (byte == 47 && !encode_slash)
          byte.chr
        else
          format("%%%02X", byte)
        end
      end.join
    end

    def unreserved?(byte)
      (byte >= 65 && byte <= 90) ||
        (byte >= 97 && byte <= 122) ||
        (byte >= 48 && byte <= 57) ||
        [45, 46, 95, 126].include?(byte)
    end
  end
end
