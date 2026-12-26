import Foundation
import Compression

/// Reads and writes the zip files that the Android app uses too.
///
/// Photos and voice notes can add up to far more than the memory of a phone. That is why the writer goes straight to a file,
/// and the reader takes one file at a time out of a zip that stays on disk.
public enum ZipArchive {
    public enum ZipError: LocalizedError, Equatable {
        case invalidArchive(String)
        case unsupportedCompression(UInt16)
        case decompressionFailed(String)
        case tooBig

        public var errorDescription: String? {
            switch self {
            case .invalidArchive(let m): return "This isn't a complete backup: \(m)."
            case .unsupportedCompression(let method): return "This file is packed in a way the app can't read (\(method))."
            case .decompressionFailed(let name): return "The backup is damaged: \(name) can't be read."
            case .tooBig: return "This is more than fits into one backup file (4 GB). Leave out the photos and voice notes."
            }
        }
    }

    public static func isZip(_ data: Data) -> Bool {
        data.count >= 4 && data[data.startIndex] == 0x50 && data[data.startIndex + 1] == 0x4B
    }

    // MARK: - Compression & CRC32

    static func deflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        var packed = Data(count: data.count)
        let room = data.count
        let written: Int = packed.withUnsafeMutableBytes { to in
            data.withUnsafeBytes { from in
                guard let toStart = to.bindMemory(to: UInt8.self).baseAddress,
                      let fromStart = from.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_encode_buffer(toStart, room, fromStart, room, nil, COMPRESSION_ZLIB)
            }
        }
        // 0 means that it did not get smaller.
        guard written > 0 else { return nil }
        packed.count = written
        return packed
    }

    static func inflate(_ data: Data, size: Int) -> Data? {
        guard size > 0 else { return Data() }
        // Nothing packs better than about 1:1032. A bigger size is made up, and would only eat memory.
        guard !data.isEmpty, size <= data.count * 1032 + 1024 else { return nil }
        var plain = Data(count: size)
        let written: Int = plain.withUnsafeMutableBytes { to in
            data.withUnsafeBytes { from in
                guard let toStart = to.bindMemory(to: UInt8.self).baseAddress,
                      let fromStart = from.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(toStart, size, fromStart, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        return written == size ? plain : nil
    }

    private static let crcTable: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        crcTable.withUnsafeBufferPointer { table in
            data.withUnsafeBytes { bytes in
                for byte in bytes { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
            }
        }
        return crc ^ 0xFFFFFFFF
    }
}

/// Writes a zip file piece by piece.
public final class ZipWriter {
    private let output: FileHandle
    private var directory = Data()
    private var offset = 0
    private var count = 0
    private static let limit = Int(UInt32.max) - 1

    public init(to file: URL) throws {
        try Data().write(to: file)
        output = try FileHandle(forWritingTo: file)
    }

    deinit { try? output.close() }

    /// - Parameter pack: false for photos and sound, which are packed already.
    public func add(_ name: String, _ data: Data, pack: Bool = true) throws {
        let title = Data(name.utf8)
        var method: UInt16 = 0
        var payload = data
        if pack, data.count > 64, let packed = ZipArchive.deflate(data) {
            method = 8
            payload = packed
        }
        guard count < Int(UInt16.max) - 1, title.count < Int(UInt16.max), data.count <= Self.limit,
              offset + payload.count + directory.count + 2 * title.count + 200 <= Self.limit else {
            throw ZipArchive.ZipError.tooBig
        }

        // Both headers share these fields: version, flags (names are UTF-8), method, time, checksum, sizes, lengths.
        var fields = Data()
        fields.appendLE(UInt16(20))
        fields.appendLE(UInt16(0x0800))
        fields.appendLE(method)
        fields.appendLE(UInt16(0))
        fields.appendLE(UInt16(0x5421))
        fields.appendLE(ZipArchive.crc32(data))
        fields.appendLE(UInt32(payload.count))
        fields.appendLE(UInt32(data.count))
        fields.appendLE(UInt16(title.count))
        fields.appendLE(UInt16(0))

        var header = Data()
        header.appendLE(UInt32(0x04034b50))
        header.append(fields)
        header.append(title)
        try output.write(contentsOf: header)
        try output.write(contentsOf: payload)

        directory.appendLE(UInt32(0x02014b50))
        directory.appendLE(UInt16(20))
        directory.append(fields)
        directory.append(Data(count: 10)) // comment, disk, attributes
        directory.appendLE(UInt32(offset))
        directory.append(title)

        offset += header.count + payload.count
        count += 1
    }

    /// Writes the table of contents. Without it the file is not a zip.
    public func finish() throws {
        var end = Data()
        end.appendLE(UInt32(0x06054b50))
        end.appendLE(UInt32(0))
        end.appendLE(UInt16(count))
        end.appendLE(UInt16(count))
        end.appendLE(UInt32(directory.count))
        end.appendLE(UInt32(offset))
        end.appendLE(UInt16(0))
        try output.write(contentsOf: directory)
        try output.write(contentsOf: end)
        try output.synchronize()
        try output.close()
    }
}

/// Reads single files out of a zip.
public struct ZipReader {
    private struct Item {
        let method: UInt16
        let crc: UInt32
        let packedSize: Int
        let size: Int
        let offset: Int
    }

    private let data: Data
    private var items: [String: Item] = [:]
    public private(set) var names: [String] = []

    /// - Parameter data: best read with `.mappedIfSafe`, so that it doesn't fill the memory.
    public init(_ data: Data) throws {
        self.data = data.startIndex == 0 ? data : Data(data)
        guard data.count >= 22, ZipArchive.isZip(data) else { throw ZipArchive.ZipError.invalidArchive("it isn't a zip file") }
        var end = -1
        for position in stride(from: self.data.count - 22, through: max(0, self.data.count - 65_557), by: -1)
        where self.data.uint32(at: position) == 0x06054b50 {
            end = position
            break
        }
        guard end >= 0 else { throw ZipArchive.ZipError.invalidArchive("the end is missing") }
        let count = Int(self.data.uint16(at: end + 10))
        let start = self.data.uint32(at: end + 16)
        guard count != Int(UInt16.max), start != UInt32.max else { throw ZipArchive.ZipError.tooBig }

        var position = Int(start)
        for _ in 0..<count {
            guard position + 46 <= self.data.count, self.data.uint32(at: position) == 0x02014b50 else {
                throw ZipArchive.ZipError.invalidArchive("its table of contents is damaged")
            }
            let nameEnd = position + 46 + Int(self.data.uint16(at: position + 28))
            guard nameEnd <= self.data.count else { throw ZipArchive.ZipError.invalidArchive("its table of contents is damaged") }
            let name = String(decoding: self.data[(position + 46)..<nameEnd], as: UTF8.self)
            let item = Item(
                method: self.data.uint16(at: position + 10),
                crc: self.data.uint32(at: position + 16),
                packedSize: Int(self.data.uint32(at: position + 20)),
                size: Int(self.data.uint32(at: position + 24)),
                offset: Int(self.data.uint32(at: position + 42))
            )
            position = nameEnd + Int(self.data.uint16(at: position + 30)) + Int(self.data.uint16(at: position + 32))
            if name.hasSuffix("/") { continue }
            if items.updateValue(item, forKey: name) == nil { names.append(name) }
        }
    }

    public func contains(_ name: String) -> Bool { items[name] != nil }

    /// The content of one file, checked against its checksum. Nil when there is no such file.
    public func read(_ name: String) throws -> Data? {
        guard let item = items[name] else { return nil }
        guard item.offset + 30 <= data.count, data.uint32(at: item.offset) == 0x04034b50 else {
            throw ZipArchive.ZipError.decompressionFailed(name)
        }
        let start = item.offset + 30 + Int(data.uint16(at: item.offset + 26)) + Int(data.uint16(at: item.offset + 28))
        let end = start + item.packedSize
        guard end <= data.count else { throw ZipArchive.ZipError.decompressionFailed(name) }

        let content: Data
        switch item.method {
        case 0:
            content = Data(data[start..<end])
        case 8:
            guard let plain = ZipArchive.inflate(Data(data[start..<end]), size: item.size) else {
                throw ZipArchive.ZipError.decompressionFailed(name)
            }
            content = plain
        default:
            throw ZipArchive.ZipError.unsupportedCompression(item.method)
        }
        // A file that was cut off or damaged on its way must not come back as if it were whole.
        guard content.count == item.size, ZipArchive.crc32(content) == item.crc else {
            throw ZipArchive.ZipError.decompressionFailed(name)
        }
        return content
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }

    func uint16(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    func uint32(at offset: Int) -> UInt32 {
        UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }
}
