import Foundation
import CryptoKit
import CommonCrypto

public enum BackupCryptoError: LocalizedError, Equatable {
    case emptyPassphrase
    case wrongPassphrase
    case corruptBackup(String)

    public var errorDescription: String? {
        switch self {
        case .emptyPassphrase:
            return "A passphrase is required."
        case .wrongPassphrase:
            return "That passphrase doesn't open this backup (or the file is damaged)."
        case .corruptBackup(let msg):
            return msg
        }
    }
}

/// Binary-compatible port of Android `BackupCrypto` (`JRNLENC1` format).
///
/// Layout: `JRNLENC1` (8) | iterations (4 BE) | salt (16) | nonce prefix (7) | chunks.
/// Key = PBKDF2-HMAC-SHA256(passphrase, salt, iterations, 256-bit).
/// Plaintext is split into 64 KiB chunks, each sealed with AES-256-GCM using nonce
/// `prefix (7) | chunkCounter (4 BE) | lastFlag (1)` and header (35 bytes) as AAD.
public enum BackupCrypto {
    private static let magic = Data("JRNLENC1".utf8)
    private static let saltLen = 16
    private static let prefixLen = 7
    private static let tagLen = 16
    private static let chunkLen = 64 * 1024
    public static let defaultIterations: UInt32 = 310_000
    public static var headerSize: Int { magic.count + 4 + saltLen + prefixLen }

    public static func isEncrypted(_ data: Data) -> Bool {
        data.count >= magic.count && data.prefix(magic.count) == magic
    }

    public static func encrypt(_ plaintext: Data, passphrase: String, iterations: UInt32 = defaultIterations) throws -> Data {
        guard !passphrase.isEmpty else { throw BackupCryptoError.emptyPassphrase }
        let salt = randomBytes(saltLen)
        let prefix = randomBytes(prefixLen)

        var header = Data(capacity: headerSize)
        header.append(magic)
        var iterBE = iterations.bigEndian
        header.append(Data(bytes: &iterBE, count: 4))
        header.append(salt)
        header.append(prefix)

        let key = try deriveKey(passphrase: passphrase, salt: salt, iterations: iterations)
        var out = Data(capacity: header.count + plaintext.count + 64)
        out.append(header)

        if plaintext.isEmpty {
            let nonce = try makeNonce(prefix: prefix, counter: 0, last: true)
            let sealed = try AES.GCM.seal(Data(), using: key, nonce: nonce, authenticating: header)
            out.append(sealed.ciphertext)
            out.append(sealed.tag)
            return out
        }

        var offset = 0
        var counter: UInt32 = 0
        while offset < plaintext.count {
            let end = min(offset + chunkLen, plaintext.count)
            let chunk = plaintext[offset..<end]
            let isLast = end == plaintext.count
            let nonce = try makeNonce(prefix: prefix, counter: counter, last: isLast)
            let sealed = try AES.GCM.seal(chunk, using: key, nonce: nonce, authenticating: header)
            out.append(sealed.ciphertext)
            out.append(sealed.tag)
            offset = end
            counter &+= 1
        }
        return out
    }

    public static func decrypt(_ ciphertext: Data, passphrase: String) throws -> Data {
        guard ciphertext.count >= headerSize else {
            throw BackupCryptoError.corruptBackup("This file is too short to be a backup.")
        }
        let header = Data(ciphertext.prefix(headerSize))
        guard isEncrypted(header) else {
            throw BackupCryptoError.corruptBackup("This isn't an encrypted Journal backup.")
        }

        let iterSlice = header[8..<12]
        let iterations: UInt32 = iterSlice.withUnsafeBytes { raw in
            UInt32(bigEndian: raw.load(as: UInt32.self))
        }
        guard (1_000...5_000_000).contains(iterations) else {
            throw BackupCryptoError.corruptBackup("This backup's header is damaged.")
        }
        let salt = Data(header[12..<(12 + saltLen)])
        let prefix = Data(header[(12 + saltLen)..<headerSize])
        let key = try deriveKey(passphrase: passphrase, salt: salt, iterations: iterations)

        let payload = ciphertext[headerSize...]
        guard payload.count >= tagLen else {
            throw BackupCryptoError.corruptBackup("This backup is truncated.")
        }

        var out = Data(capacity: payload.count)
        let encChunkLen = chunkLen + tagLen
        var offset = payload.startIndex
        var counter: UInt32 = 0
        while offset < payload.endIndex {
            let remaining = payload.distance(from: offset, to: payload.endIndex)
            guard remaining >= tagLen else {
                throw BackupCryptoError.corruptBackup("This backup is truncated.")
            }
            let take = min(encChunkLen, remaining)
            let nextOffset = payload.index(offset, offsetBy: take)
            let isLast = nextOffset == payload.endIndex
            let ctEnd = payload.index(nextOffset, offsetBy: -tagLen)
            let ct = payload[offset..<ctEnd]
            let tag = payload[ctEnd..<nextOffset]

            let nonce = try makeNonce(prefix: prefix, counter: counter, last: isLast)
            do {
                let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ct, tag: tag)
                let plain = try AES.GCM.open(box, using: key, authenticating: header)
                out.append(plain)
            } catch {
                if counter == 0 {
                    throw BackupCryptoError.wrongPassphrase
                }
                throw BackupCryptoError.corruptBackup("This backup is damaged or incomplete (chunk \(counter) failed its check).")
            }
            offset = nextOffset
            counter &+= 1
        }
        return out
    }

    private static func makeNonce(prefix: Data, counter: UInt32, last: Bool) throws -> AES.GCM.Nonce {
        var raw = Data(capacity: 12)
        raw.append(prefix)
        var counterBE = counter.bigEndian
        raw.append(Data(bytes: &counterBE, count: 4))
        raw.append(last ? 1 : 0)
        return try AES.GCM.Nonce(data: raw)
    }

    private static func deriveKey(passphrase: String, salt: Data, iterations: UInt32) throws -> SymmetricKey {
        let derived = try pbkdf2SHA256(password: passphrase, salt: salt, iterations: iterations, keyByteCount: 32)
        return SymmetricKey(data: derived)
    }

    public static func pbkdf2SHA256(password: String, salt: Data, iterations: UInt32, keyByteCount: Int) throws -> Data {
        let passwordData = Data(password.utf8)
        var derived = Data(repeating: 0, count: keyByteCount)
        let status: Int32 = derived.withUnsafeMutableBytes { derivedBytes in
            salt.withUnsafeBytes { saltBytes in
                passwordData.withUnsafeBytes { passBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passBytes.baseAddress?.assumingMemoryBound(to: Int8.self),
                        passwordData.count,
                        saltBytes.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        iterations,
                        derivedBytes.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        keyByteCount
                    )
                }
            }
        }
        guard status == kCCSuccess else {
            throw BackupCryptoError.corruptBackup("Key derivation failed (status \(status)).")
        }
        return derived
    }

    public static func randomBytes(_ count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        for i in 0..<count {
            bytes[i] = UInt8.random(in: 0...255)
        }
        #if canImport(Security)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        #endif
        return Data(bytes)
    }
}

/// Salted PBKDF2-HMAC-SHA256 PIN hasher matching Android `PinHasher`.
public enum PinHasher {
    public static let defaultIterations: UInt32 = 120_000

    public static func hash(_ pin: String, iterations: UInt32 = defaultIterations) -> String {
        let salt = BackupCrypto.randomBytes(16)
        let derived = (try? BackupCrypto.pbkdf2SHA256(password: pin, salt: salt, iterations: iterations, keyByteCount: 32)) ?? Data()
        return "\(iterations):\(salt.base64EncodedString()):\(derived.base64EncodedString())"
    }

    public static func verify(_ pin: String, stored: String) -> Bool {
        let parts = stored.split(separator: ":")
        guard parts.count == 3,
              let iterations = UInt32(parts[0]),
              let salt = Data(base64Encoded: String(parts[1])),
              let expected = Data(base64Encoded: String(parts[2])),
              let actual = try? BackupCrypto.pbkdf2SHA256(password: pin, salt: salt, iterations: iterations, keyByteCount: expected.count),
              actual.count == expected.count else { return false }
        var diff: UInt8 = 0
        for (a, b) in zip(actual, expected) {
            diff |= (a ^ b)
        }
        return diff == 0
    }
}
