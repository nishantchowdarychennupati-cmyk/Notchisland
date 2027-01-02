import Foundation

/// Where files go to get a link: a bucket of your own (Amazon S3, Cloudflare R2 and others that speak the same language).
struct CloudPlace: Codable, Equatable {
    /// "https://abc123.r2.cloudflarestorage.com" or "https://s3.eu-central-1.amazonaws.com"
    var endpoint = ""
    var region = "auto"
    var bucket = ""
    var key = ""
    /// A public address of the bucket, if it has one. Without it the links are signed and end after a while.
    var publicAddress = ""
    /// How many days a signed link works. Seven at most, says Amazon.
    var days = 7

    var isReady: Bool { !endpoint.isEmpty && !bucket.isEmpty && !key.isEmpty && host != nil }
    var host: String? { URL(string: endpoint.contains("://") ? endpoint : "https://" + endpoint)?.host }

    /// Letters, digits and -_.~ as they are, all else in hex.
    static func escape(_ text: String, keepsSlash: Bool = false) -> String {
        text.utf8.map { byte in
            switch byte {
            case 65...90, 97...122, 48...57, 45, 95, 46, 126: return String(UnicodeScalar(byte))
            case 47 where keepsSlash: return "/"
            default: return String(format: "%%%02X", byte)
            }
        }.joined()
    }

    /// An address anybody can use for a while, signed the way S3 wants it (Signature Version 4, in the query).
    func signed(_ method: String, _ object: String, secret: String, seconds: Int, at date: Date, hash: ([UInt8]) -> [UInt8], sign: ([UInt8], [UInt8]) -> [UInt8]) -> URL? {
        guard let host else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "UTC")
        format.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let stamp = format.string(from: date), day = String(stamp.prefix(8)), scope = "\(day)/\(region)/s3/aws4_request"
        let path = "/" + Self.escape(bucket) + "/" + Self.escape(object, keepsSlash: true)
        let query = [("X-Amz-Algorithm", "AWS4-HMAC-SHA256"), ("X-Amz-Credential", key + "/" + scope), ("X-Amz-Date", stamp), ("X-Amz-Expires", String(seconds)), ("X-Amz-SignedHeaders", "host")]
            .map { Self.escape($0.0) + "=" + Self.escape($0.1) }.joined(separator: "&")
        func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }
        let request = [method, path, query, "host:" + host, "", "host", "UNSIGNED-PAYLOAD"].joined(separator: "\n")
        let text = ["AWS4-HMAC-SHA256", stamp, scope, hex(hash(Array(request.utf8)))].joined(separator: "\n")
        var k = Array(("AWS4" + secret).utf8)
        for part in [day, region, "s3", "aws4_request", text] { k = sign(k, Array(part.utf8)) }
        return URL(string: "https://" + host + path + "?" + query + "&X-Amz-Signature=" + hex(k))
    }

    func publicLink(_ object: String) -> URL? {
        guard !publicAddress.isEmpty else { return nil }
        let base = publicAddress.contains("://") ? publicAddress : "https://" + publicAddress
        return URL(string: (base.hasSuffix("/") ? String(base.dropLast()) : base) + "/" + Self.escape(object, keepsSlash: true))
    }
}
