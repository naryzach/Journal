import Foundation

/// The names of the backups, the same as in the Android app, so both can use one folder.
public enum BackupNames {
    private static let prefix = "journal-backup-"
    private static let zipExt = ".zip"
    private static let encExt = ".zip.enc"

    public static func isBackup(_ name: String) -> Bool {
        name.hasPrefix(prefix) && (name.hasSuffix(zipExt) || name.hasSuffix(encExt)) && !name.contains("/") && !name.contains("\\")
    }

    public static func isEncrypted(_ name: String) -> Bool { name.hasSuffix(encExt) }

    /// The name while the file is still on its way. Not `.part`: Nextcloud refuses names that end like that.
    public static func unfinished(_ name: String) -> String { ".\(name).tmp" }

    public static func isUnfinished(_ name: String) -> Bool {
        name.hasPrefix(".\(prefix)") && (name.hasSuffix(".tmp") || name.hasSuffix(".part")) && !name.contains("/")
    }

    private static func stamp() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }

    public static func forDate(_ date: Date = Date(), encrypted: Bool) -> String {
        prefix + stamp().string(from: date) + (encrypted ? encExt : zipExt)
    }

    /// When the backup was made, as the user reads it.
    public static func label(for name: String) -> String {
        var text = name
        if text.hasPrefix(prefix) { text = String(text.dropFirst(prefix.count)) }
        if text.hasSuffix(encExt) {
            text = String(text.dropLast(encExt.count))
        } else if text.hasSuffix(zipExt) {
            text = String(text.dropLast(zipExt.count))
        }
        guard let date = stamp().date(from: text) else { return text }
        let out = DateFormatter()
        out.dateStyle = .medium
        out.timeStyle = .short
        return out.string(from: date)
    }

    public static func mimeFor(_ name: String) -> String {
        name.contains(encExt) ? "application/octet-stream" : "application/zip"
    }
}
