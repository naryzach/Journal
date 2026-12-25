import Foundation
import Compression

/// Lightweight pure-Swift ZIP archive reader/writer using Apple's `Compression` framework (raw deflate + store).
/// Produces standard `.zip` files interoperable with Android's `java.util.zip` and macOS/iOS Files.
public enum ZipArchive {
    public struct Entry: Sendable {
        public let path: String
        public let data: Data

        public init(path: String, data: Data) {
            self.path = path
            self.data = data
        }
    }

    public enum ZipError: LocalizedError {
        case invalidArchive(String)
        case unsupportedCompression(UInt16)
        case decompressionFailed(String)

        public var errorDescription: String? {
            switch self {
            case .invalidArchive(let m): return "Invalid ZIP archive: \(m)"
            case .unsupportedCompression(let method): return "Unsupported ZIP compression method \(method)"
            case .decompressionFailed(let name): return "Failed to decompress \(name)"
            }
        }
    }

    // MARK: - Create ZIP

    public static func create(entries: [Entry]) -> Data {
        var out = Data()
        var centralDir = Data()
        var entryCount: UInt16 = 0

        for entry in entries {
            let nameData = Data(entry.path.utf8)
            let uncompressed = entry.data
            let crc = crc32(uncompressed)

            // Try raw deflate (method 8); fall back to store (method 0) if smaller or empty
            var method: UInt16 = 0
            var payload = uncompressed
            if uncompressed.count > 64, let deflated = rawDeflate(uncompressed), deflated.count < uncompressed.count {
                method = 8
                payload = deflated
            }

            let localOffset = UInt32(out.count)
            // Local file header
            out.appendLE(UInt32(0x04034b50))
            out.appendLE(UInt16(20)) // version needed
            out.appendLE(UInt16(0x0800)) // UTF-8 flag
            out.appendLE(method)
            out.appendLE(UInt16(0)) // mod time
            out.appendLE(UInt16(0x5421)) // mod date
            out.appendLE(crc)
            out.appendLE(UInt32(payload.count))
            out.appendLE(UInt32(uncompressed.count))
            out.appendLE(UInt16(nameData.count))
            out.appendLE(UInt16(0)) // extra length
            out.append(nameData)
            out.append(payload)

            // Central directory header
            centralDir.appendLE(UInt32(0x02014b50))
            centralDir.appendLE(UInt16(20)) // version made by
            centralDir.appendLE(UInt16(20)) // version needed
            centralDir.appendLE(UInt16(0x0800)) // UTF-8 flag
            centralDir.appendLE(method)
            centralDir.appendLE(UInt16(0))
            centralDir.appendLE(UInt16(0x5421))
            centralDir.appendLE(crc)
            centralDir.appendLE(UInt32(payload.count))
            centralDir.appendLE(UInt32(uncompressed.count))
            centralDir.appendLE(UInt16(nameData.count))
            centralDir.appendLE(UInt16(0)) // extra
            centralDir.appendLE(UInt16(0)) // comment
            centralDir.appendLE(UInt16(0)) // disk start
            centralDir.appendLE(UInt16(0)) // internal attrs
            centralDir.appendLE(UInt32(0)) // external attrs
            centralDir.appendLE(localOffset)
            centralDir.append(nameData)

            entryCount &+= 1
        }

        let cdOffset = UInt32(out.count)
        let cdSize = UInt32(centralDir.count)
        out.append(centralDir)

        // End of central directory
        out.appendLE(UInt32(0x06054b50))
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(0))
        out.appendLE(entryCount)
        out.appendLE(entryCount)
        out.appendLE(cdSize)
        out.appendLE(cdOffset)
        out.appendLE(UInt16(0))

        return out
    }

    // MARK: - Read ZIP

    public static func read(_ data: Data) throws -> [String: Data] {
        guard data.count >= 22 else { throw ZipError.invalidArchive("File too small") }
        // Locate End of Central Directory signature 0x06054b50
        let searchStart = max(0, data.count - 65557)
        var eocdOffset: Int?
        for pos in stride(from: data.count - 22, through: searchStart, by: -1) {
            if data.readUInt32LE(at: pos) == 0x06054b50 {
                eocdOffset = pos
                break
            }
        }
        guard let eocd = eocdOffset else { throw ZipError.invalidArchive("Missing EOCD") }
        let totalEntries = Int(data.readUInt16LE(at: eocd + 10))
        let cdOffset = Int(data.readUInt32LE(at: eocd + 16))
        guard cdOffset >= 0, cdOffset < data.count else { throw ZipError.invalidArchive("Bad central directory offset") }

        var results: [String: Data] = [:]
        var pos = cdOffset
        for _ in 0..<totalEntries {
            guard pos + 46 <= data.count, data.readUInt32LE(at: pos) == 0x02014b50 else {
                throw ZipError.invalidArchive("Corrupt central directory entry")
            }
            let method = data.readUInt16LE(at: pos + 10)
            let compSize = Int(data.readUInt32LE(at: pos + 20))
            let uncompSize = Int(data.readUInt32LE(at: pos + 24))
            let nameLen = Int(data.readUInt16LE(at: pos + 28))
            let extraLen = Int(data.readUInt16LE(at: pos + 30))
            let commentLen = Int(data.readUInt16LE(at: pos + 32))
            let localOffset = Int(data.readUInt32LE(at: pos + 42))

            let nameEnd = pos + 46 + nameLen
            guard nameEnd <= data.count else { throw ZipError.invalidArchive("Truncated filename") }
            let name = String(data: data[(pos + 46)..<nameEnd], encoding: .utf8) ?? ""
            pos = nameEnd + extraLen + commentLen

            if name.hasSuffix("/") { continue }

            guard localOffset + 30 <= data.count, data.readUInt32LE(at: localOffset) == 0x04034b50 else {
                throw ZipError.invalidArchive("Bad local header for \(name)")
            }
            let localNameLen = Int(data.readUInt16LE(at: localOffset + 26))
            let localExtraLen = Int(data.readUInt16LE(at: localOffset + 28))
            let dataStart = localOffset + 30 + localNameLen + localExtraLen
            let dataEnd = dataStart + compSize
            guard dataEnd <= data.count else { throw ZipError.invalidArchive("Truncated entry \(name)") }

            let rawPayload = Data(data[dataStart..<dataEnd])
            switch method {
            case 0:
                results[name] = rawPayload
            case 8:
                guard let inflated = rawInflate(rawPayload, expectedSize: max(uncompSize, 1024)) else {
                    throw ZipError.decompressionFailed(name)
                }
                results[name] = inflated
            default:
                throw ZipError.unsupportedCompression(method)
            }
        }
        return results
    }

    // MARK: - Deflate / Inflate & CRC32

    private static func rawDeflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return Data() }
        let dstSize = max(data.count + 512, 1024)
        var dst = Data(count: dstSize)
        let written: Int = dst.withUnsafeMutableBytes { dstBuf in
            data.withUnsafeBytes { srcBuf in
                guard let dstPtr = dstBuf.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let srcPtr = srcBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                return compression_encode_buffer(dstPtr, dstSize, srcPtr, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        dst.count = written
        return dst
    }

    private static func rawInflate(_ data: Data, expectedSize: Int) -> Data? {
        guard !data.isEmpty else { return Data() }
        var dstSize = max(expectedSize + 256, data.count * 4, 4096)
        for _ in 0..<5 {
            var dst = Data(count: dstSize)
            let written: Int = dst.withUnsafeMutableBytes { dstBuf in
                data.withUnsafeBytes { srcBuf in
                    guard let dstPtr = dstBuf.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let srcPtr = srcBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                    return compression_decode_buffer(dstPtr, dstSize, srcPtr, data.count, nil, COMPRESSION_ZLIB)
                }
            }
            if written > 0 && written < dstSize {
                dst.count = written
                return dst
            }
            dstSize *= 4
        }
        return nil
    }

    private static let crcTable: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var v = value.littleEndian
        append(Data(bytes: &v, count: 2))
    }

    mutating func appendLE(_ value: UInt32) {
        var v = value.littleEndian
        append(Data(bytes: &v, count: 4))
    }

    func readUInt16LE(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }
}
