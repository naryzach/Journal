import Foundation
import CryptoKit
import Security

/// Self-signed TLS certificate pinning without a trust-all manager (port of Android `PinnedTls.kt`, commit c2dda49).
///
/// - `fingerprint(derData:)` computes colon-separated uppercase SHA-256 hex (`AA:BB:...`).
/// - `matches(derData:pinnedSha256:)` checks exact SHA-256 fingerprint match (case-insensitive, whitespace-tolerant).
/// - `PinnedTlsDelegate` validates normally via `SecTrustEvaluateWithError` first, and only falls back
///   to trusting the server if the leaf certificate's SHA-256 matches the exact pinned fingerprint.
/// - `fetchFingerprint(url:)` inspects the server's leaf certificate during TLS handshake and ALWAYS
///   cancels the challenge (never trusts anything, sends no HTTP request or credentials).
public enum PinnedTls {
    public static func fingerprint(derData: Data) -> String {
        let digest = SHA256.hash(data: derData)
        return digest.map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    public static func normalizeFingerprint(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: " ", with: "")
    }

    public static func matches(derData: Data, pinnedSha256: String) -> Bool {
        let expected = normalizeFingerprint(pinnedSha256)
        guard !expected.isEmpty else { return false }
        return fingerprint(derData: derData) == expected
    }

    public static func leafCertificateData(from trust: SecTrust) -> Data? {
        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first else {
            return nil
        }
        return SecCertificateCopyData(leaf) as Data
    }

    /// Connects to an HTTPS URL solely to inspect its leaf certificate SHA-256 fingerprint.
    /// Always cancels the TLS challenge so no HTTP request or credentials are ever transmitted.
    public static func fetchFingerprint(url urlString: String) async throws -> String {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: normalized), url.scheme?.lowercased() == "https", url.host != nil else {
            throw WebDavError.other("That address isn't using HTTPS, so there is no certificate to trust.")
        }

        let inspector = CertificateInspectorDelegate()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 10
        let session = URLSession(configuration: config, delegate: inspector, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        do {
            _ = try await session.data(for: request)
        } catch {
            // Expected: the inspector always cancels the challenge after recording the certificate.
            if inspector.leafFingerprint == nil {
                throw WebDavError.network("Couldn't reach that address to read its certificate (\(error.localizedDescription)).")
            }
        }

        guard let fp = inspector.leafFingerprint else {
            throw WebDavError.other("The server didn't present a certificate.")
        }
        return fp
    }
}

/// URLSessionDelegate that validates server trust via system roots first, and only falls back
/// to accepting an exact user-approved SHA-256 leaf certificate fingerprint. Never acts as trust-all.
public final class PinnedTlsDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    public let pinnedSha256: String

    public init(pinnedSha256: String) {
        self.pinnedSha256 = PinnedTls.normalizeFingerprint(pinnedSha256)
        super.init()
    }

    public func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        // First try standard system trust evaluation
        var error: CFError?
        if SecTrustEvaluateWithError(trust, &error) {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }

        // Only if a specific fingerprint was explicitly pinned by the user, check exact match on leaf cert
        if !pinnedSha256.isEmpty,
           let leafData = PinnedTls.leafCertificateData(from: trust),
           PinnedTls.matches(derData: leafData, pinnedSha256: pinnedSha256) {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }

        completionHandler(.cancelAuthenticationChallenge, nil)
    }
}

/// Records the server's leaf certificate SHA-256 and ALWAYS cancels the authentication challenge.
/// Never trusts any certificate.
private final class CertificateInspectorDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var _leafFingerprint: String?

    var leafFingerprint: String? {
        lock.lock()
        defer { lock.unlock() }
        return _leafFingerprint
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust,
           let leafData = PinnedTls.leafCertificateData(from: trust) {
            lock.lock()
            _leafFingerprint = PinnedTls.fingerprint(derData: leafData)
            lock.unlock()
        }
        // Always cancel: we are only inspecting the certificate, never trusting or sending HTTP traffic.
        completionHandler(.cancelAuthenticationChallenge, nil)
    }
}
