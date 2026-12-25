import Foundation

public struct RemoteBackup: Identifiable, Equatable, Sendable {
    public var id: String { handle }
    public let name: String
    public let sizeBytes: Int64
    public let modifiedAt: Int64
    public let handle: String

    public init(name: String, sizeBytes: Int64, modifiedAt: Int64, handle: String) {
        self.name = name
        self.sizeBytes = sizeBytes
        self.modifiedAt = modifiedAt
        self.handle = handle
    }

    public var isEncrypted: Bool { BackupNames.isEncrypted(name) }
}

public enum WebDavError: LocalizedError, Equatable {
    case auth(String)
    case notFound(String)
    case certificate(String)
    case network(String)
    case other(String)

    public var errorDescription: String? {
        switch self {
        case .auth(let m), .notFound(let m), .certificate(let m), .network(let m), .other(let m):
            return m
        }
    }

    public var isCertificateError: Bool {
        if case .certificate = self { return true }
        return false
    }
}

public enum BackupNames {
    private static let prefix = "journal-backup-"
    private static let zipExt = ".zip"
    private static let encExt = ".zip.enc"
    private static let partExt = ".part"

    public static func isBackup(_ name: String) -> Bool {
        name.hasPrefix(prefix) && (name.hasSuffix(zipExt) || name.hasSuffix(encExt))
    }

    public static func isEncrypted(_ name: String) -> Bool {
        name.hasSuffix(encExt)
    }

    public static func unfinished(_ name: String) -> String {
        ".\(name)\(partExt)"
    }

    public static func isUnfinished(_ name: String) -> Bool {
        name.hasPrefix(".\(prefix)") && name.hasSuffix(partExt)
    }

    public static func forDate(_ date: Date = Date(), encrypted: Bool) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return prefix + f.string(from: date) + (encrypted ? encExt : zipExt)
    }

    public static func label(for name: String) -> String {
        var stamp = name
        if stamp.hasPrefix(prefix) { stamp = String(stamp.dropFirst(prefix.count)) }
        if stamp.hasSuffix(encExt) { stamp = String(stamp.dropLast(encExt.count)) }
        else if stamp.hasSuffix(zipExt) { stamp = String(stamp.dropLast(zipExt.count)) }

        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyyMMdd-HHmmss"
        guard let d = parser.date(from: stamp) else { return stamp }

        let out = DateFormatter()
        out.dateFormat = "MMM d, yyyy  h:mm a"
        return out.string(from: d)
    }

    public static func mimeFor(_ name: String) -> String {
        isEncrypted(name) ? "application/octet-stream" : "application/zip"
    }
}

/// WebDAV client matching Android `WebDavBackupDestination.kt` with atomic `.part` + `MOVE` uploads
/// and self-signed TLS certificate pinning via `PinnedTlsDelegate`.
public final class WebDavClient: @unchecked Sendable {
    public let baseURL: URL
    public let user: String
    public let password: String
    public let folder: String
    public let trustedCertSha256: String
    private let session: URLSession

    public var description: String {
        let segs = folderSegments()
        let host = baseURL.host ?? baseURL.absoluteString
        return segs.isEmpty ? host : "\(host)/\(segs.joined(separator: "/"))"
    }

    public init(
        baseUrl: String,
        user: String,
        password: String,
        folder: String = "Journal",
        trustedCertSha256: String = ""
    ) throws {
        self.baseURL = try Self.normalize(baseUrl)
        self.user = user
        self.password = password
        self.folder = folder
        self.trustedCertSha256 = trustedCertSha256

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 180
        let delegate = PinnedTlsDelegate(pinnedSha256: trustedCertSha256)
        self.session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    public static func normalize(_ raw: String) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw WebDavError.other("Enter a WebDAV server address.")
        }
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard var url = URL(string: withScheme), url.host != nil else {
            throw WebDavError.other("That doesn't look like a valid server address.")
        }
        if url.path.count > 1 && url.path.hasSuffix("/") {
            var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            comps?.path = String(url.path.dropLast())
            if let fixed = comps?.url { url = fixed }
        }
        return url
    }

    private func folderSegments() -> [String] {
        folder.split(separator: "/")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    private func urlFor(segments: [String], directory: Bool) -> URL {
        var u = baseURL
        for s in segments {
            u.appendPathComponent(s, isDirectory: false)
        }
        if directory && !u.absoluteString.hasSuffix("/") {
            if let withSlash = URL(string: u.absoluteString + "/") {
                return withSlash
            }
        }
        return u
    }

    private func folderURL() -> URL { urlFor(segments: folderSegments(), directory: true) }
    private func fileURL(_ name: String) -> URL { urlFor(segments: folderSegments() + [name], directory: false) }

    private static let propfindBody = Data(
        """
        <?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:getcontentlength/><d:getlastmodified/><d:resourcetype/></d:prop></d:propfind>
        """.utf8
    )

    private func makeRequest(
        url: URL,
        method: String,
        body: Data? = nil,
        contentType: String? = nil,
        depth: String? = nil,
        moveTo: URL? = nil
    ) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        let cred = Data("\(user):\(password)".utf8).base64EncodedString()
        req.setValue("Basic \(cred)", forHTTPHeaderField: "Authorization")
        if let ct = contentType { req.setValue(ct, forHTTPHeaderField: "Content-Type") }
        if let d = depth { req.setValue(d, forHTTPHeaderField: "Depth") }
        if let dest = moveTo {
            req.setValue(dest.absoluteString, forHTTPHeaderField: "Destination")
            req.setValue("T", forHTTPHeaderField: "Overwrite")
        }
        req.httpBody = body
        return req
    }

    private func send(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw WebDavError.other("Unexpected non-HTTP response.")
            }
            return (data, http)
        } catch let e as WebDavError {
            throw e
        } catch let urlError as URLError {
            switch urlError.code {
            case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
                 .serverCertificateHasUnknownRoot, .secureConnectionFailed, .cancelled:
                if urlError.code == .cancelled || urlError.localizedDescription.lowercased().contains("certificate") || urlError.code == .secureConnectionFailed || urlError.code == .serverCertificateUntrusted || urlError.code == .serverCertificateHasUnknownRoot {
                    throw WebDavError.certificate("The server's certificate isn't trusted.")
                }
                throw WebDavError.network(urlError.localizedDescription)
            case .cannotFindHost:
                throw WebDavError.network("Can't find the server \"\(baseURL.host ?? "")\". Check the address and network.")
            case .cannotConnectToHost:
                throw WebDavError.network("Couldn't connect to \(baseURL.host ?? ""). Is WebDAV running?")
            case .timedOut:
                throw WebDavError.network("The server took too long to respond.")
            default:
                throw WebDavError.network("Network error: \(urlError.localizedDescription)")
            }
        } catch {
            throw WebDavError.network(error.localizedDescription)
        }
    }

    private func expect(_ http: HTTPURLResponse, ok: Set<Int>) throws {
        if ok.contains(http.statusCode) { return }
        switch http.statusCode {
        case 401: throw WebDavError.auth("The server rejected the username or password.")
        case 403: throw WebDavError.auth("Access denied. Does this user have write permission on that folder?")
        case 404: throw WebDavError.notFound("That path wasn't found on the server. Check the URL.")
        case 405: throw WebDavError.other("The server doesn't allow that WebDAV operation here (405).")
        case 409: throw WebDavError.notFound("A parent folder is missing on the server (409).")
        case 507: throw WebDavError.other("The server is out of storage space.")
        default: throw WebDavError.other("The server answered HTTP \(http.statusCode).")
        }
    }

    private func ensureFolder() async throws {
        let segs = folderSegments()
        guard !segs.isEmpty else { return }
        for depth in 1...segs.count {
            let u = urlFor(segments: Array(segs.prefix(depth)), directory: true)
            let (_, http) = try await send(makeRequest(url: u, method: "MKCOL"))
            if ![200, 201, 204, 301, 302, 405].contains(http.statusCode) {
                try expect(http, ok: [201])
            }
        }
    }

    public func test() async throws -> String {
        let (_, r1) = try await send(makeRequest(
            url: urlFor(segments: [], directory: true),
            method: "PROPFIND",
            body: Self.propfindBody,
            contentType: "application/xml",
            depth: "0"
        ))
        try expect(r1, ok: [200, 207])
        try await ensureFolder()
        let probe = fileURL(".journal-write-test")
        let (_, r2) = try await send(makeRequest(url: probe, method: "PUT", body: Data("ok".utf8), contentType: "text/plain"))
        try expect(r2, ok: [200, 201, 204])
        _ = try? await send(makeRequest(url: probe, method: "DELETE"))
        return "Connected to \(description) and can write there."
    }

    public func list() async throws -> [RemoteBackup] {
        let all = try await listAllFiles()
        return all.filter { BackupNames.isBackup($0.name) }.sorted { $0.name > $1.name }
    }

    private func listAllFiles() async throws -> [RemoteBackup] {
        let (data, http) = try await send(makeRequest(
            url: folderURL(),
            method: "PROPFIND",
            body: Self.propfindBody,
            contentType: "application/xml",
            depth: "1"
        ))
        if http.statusCode == 404 { return [] }
        try expect(http, ok: [200, 207])
        return Self.parseMultiStatus(data)
    }

    public func upload(name: String, data: Data) async throws {
        try await ensureFolder()
        let partName = BackupNames.unfinished(name)
        let partUrl = fileURL(partName)
        let finalUrl = fileURL(name)
        let mime = BackupNames.mimeFor(name)

        let (_, putResp) = try await send(makeRequest(url: partUrl, method: "PUT", body: data, contentType: mime))
        try expect(putResp, ok: [200, 201, 204])

        let (_, moveResp) = try await send(makeRequest(url: partUrl, method: "MOVE", moveTo: finalUrl))
        if ![200, 201, 204].contains(moveResp.statusCode) {
            _ = try? await send(makeRequest(url: partUrl, method: "DELETE"))
            let (_, directResp) = try await send(makeRequest(url: finalUrl, method: "PUT", body: data, contentType: mime))
            try expect(directResp, ok: [200, 201, 204])
        }
    }

    public func removeUnfinished() async throws {
        let all = try await listAllFiles()
        for f in all where BackupNames.isUnfinished(f.name) {
            _ = try? await send(makeRequest(url: fileURL(f.handle), method: "DELETE"))
        }
    }

    public func download(_ backup: RemoteBackup) async throws -> Data {
        let (data, http) = try await send(makeRequest(url: fileURL(backup.handle), method: "GET"))
        try expect(http, ok: [200])
        return data
    }

    public func delete(_ backup: RemoteBackup) async throws {
        let (_, http) = try await send(makeRequest(url: fileURL(backup.handle), method: "DELETE"))
        try expect(http, ok: [200, 202, 204, 404])
    }

    // MARK: - XML MultiStatus Parser

    public static func parseMultiStatus(_ xmlData: Data) -> [RemoteBackup] {
        let parser = MultiStatusParser()
        let xml = XMLParser(data: xmlData)
        xml.delegate = parser
        xml.shouldProcessNamespaces = true
        xml.parse()
        return parser.results
    }
}

private final class MultiStatusParser: NSObject, XMLParserDelegate {
    var results: [RemoteBackup] = []
    private var inResponse = false
    private var isCollection = false
    private var currentElement = ""
    private var currentText = ""
    private var href = ""
    private var contentLength: Int64 = 0
    private var lastModified: Int64 = 0

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let local = elementName.lowercased()
        currentElement = local
        currentText = ""
        if local == "response" {
            inResponse = true
            isCollection = false
            href = ""
            contentLength = 0
            lastModified = 0
        } else if inResponse && local == "collection" {
            isCollection = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = elementName.lowercased()
        guard inResponse else { return }
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch local {
        case "href":
            href = trimmed
        case "getcontentlength":
            contentLength = Int64(trimmed) ?? 0
        case "getlastmodified":
            lastModified = parseRFC1123(trimmed) ?? 0
        case "response":
            if !isCollection && !href.isEmpty {
                let cleanHref = href.hasSuffix("/") ? String(href.dropLast()) : href
                let rawName = cleanHref.components(separatedBy: "/").last ?? ""
                let decoded = rawName.removingPercentEncoding ?? rawName
                if !decoded.isEmpty {
                    results.append(RemoteBackup(name: decoded, sizeBytes: contentLength, modifiedAt: lastModified, handle: decoded))
                }
            }
            inResponse = false
        default:
            break
        }
        currentText = ""
    }

    private func parseRFC1123(_ s: String) -> Int64? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let d = f.date(from: s) else { return nil }
        return Int64(d.timeIntervalSince1970 * 1000)
    }
}
