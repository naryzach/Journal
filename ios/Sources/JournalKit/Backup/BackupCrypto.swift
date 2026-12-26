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
        var out = Data(capacity: plaintext.count + 1024)
        try encrypt(plaintext, passphrase: passphrase, iterations: iterations) { out.append($0) }
        return out
    }

    /// Encrypts a file without taking all of it into memory.
    public static func encrypt(_ file: URL, to target: URL, passphrase: String, iterations: UInt32 = defaultIterations) throws {
        let plaintext = try Data(contentsOf: file, options: .mappedIfSafe)
        try write(to: target) { sink in
            try encrypt(plaintext, passphrase: passphrase, iterations: iterations, sink: sink)
        }
    }

    public static func decrypt(_ ciphertext: Data, passphrase: String) throws -> Data {
        var out = Data(capacity: ciphertext.count)
        try decrypt(ciphertext, passphrase: passphrase) { out.append($0) }
        return out
    }

    /// Decrypts a file without taking all of it into memory.
    public static func decrypt(_ file: URL, to target: URL, passphrase: String) throws {
        let ciphertext = try Data(contentsOf: file, options: .mappedIfSafe)
        try write(to: target) { sink in try decrypt(ciphertext, passphrase: passphrase, sink: sink) }
    }

    private static func write(to file: URL, _ body: ((Data) throws -> Void) throws -> Void) throws {
        try Data().write(to: file)
        let output = try FileHandle(forWritingTo: file)
        do {
            try body { try output.write(contentsOf: $0) }
            try output.close()
        } catch {
            try? output.close()
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    private static func encrypt(_ plaintext: Data, passphrase: String, iterations: UInt32, sink: (Data) throws -> Void) throws {
        guard !passphrase.isEmpty else { throw BackupCryptoError.emptyPassphrase }
        let salt = randomBytes(saltLen)
        let prefix = randomBytes(prefixLen)

        var header = Data(capacity: headerSize)
        header.append(magic)
        header.append(bigEndian(iterations))
        header.append(salt)
        header.append(prefix)

        let key = try deriveKey(passphrase: passphrase, salt: salt, iterations: iterations)
        try sink(header)

        // An empty backup still has one (empty) chunk, which proves the passphrase.
        var offset = plaintext.startIndex
        var counter: UInt32 = 0
        repeat {
            try Task.checkCancellation()
            let end = min(offset + chunkLen, plaintext.endIndex)
            try autoreleasepool {
                let nonce = try makeNonce(prefix: prefix, counter: counter, last: end == plaintext.endIndex)
                let sealed = try AES.GCM.seal(plaintext[offset..<end], using: key, nonce: nonce, authenticating: header)
                try sink(sealed.ciphertext + sealed.tag)
            }
            offset = end
            counter &+= 1
        } while offset < plaintext.endIndex
    }

    private static func decrypt(_ ciphertext: Data, passphrase: String, sink: (Data) throws -> Void) throws {
        guard ciphertext.count >= headerSize else {
            throw BackupCryptoError.corruptBackup("This file is too short to be a backup.")
        }
        let header = Data(ciphertext.prefix(headerSize))
        guard isEncrypted(header) else {
            throw BackupCryptoError.corruptBackup("This isn't an encrypted Journal backup.")
        }

        let iterations = header[8..<12].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard (1_000...5_000_000).contains(iterations) else {
            throw BackupCryptoError.corruptBackup("This backup's header is damaged.")
        }
        let salt = Data(header[12..<(12 + saltLen)])
        let prefix = Data(header[(12 + saltLen)..<headerSize])
        let key = try deriveKey(passphrase: passphrase, salt: salt, iterations: iterations)

        let payload = ciphertext.dropFirst(headerSize)
        var offset = payload.startIndex
        var counter: UInt32 = 0
        repeat {
            try Task.checkCancellation()
            guard payload.endIndex - offset >= tagLen else {
                throw BackupCryptoError.corruptBackup("This backup is incomplete.")
            }
            let next = min(offset + chunkLen + tagLen, payload.endIndex)
            try autoreleasepool {
                let nonce = try makeNonce(prefix: prefix, counter: counter, last: next == payload.endIndex)
                let plain: Data
                do {
                    let box = try AES.GCM.SealedBox(
                        nonce: nonce, ciphertext: payload[offset..<(next - tagLen)], tag: payload[(next - tagLen)..<next]
                    )
                    plain = try AES.GCM.open(box, using: key, authenticating: header)
                } catch {
                    throw counter == 0
                        ? BackupCryptoError.wrongPassphrase
                        : BackupCryptoError.corruptBackup("This backup is damaged or incomplete.")
                }
                try sink(plain)
            }
            offset = next
            counter &+= 1
        } while offset < payload.endIndex
    }

    private static func bigEndian(_ value: UInt32) -> Data {
        Swift.withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    private static func makeNonce(prefix: Data, counter: UInt32, last: Bool) throws -> AES.GCM.Nonce {
        var raw = Data(capacity: 12)
        raw.append(prefix)
        raw.append(bigEndian(counter))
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
