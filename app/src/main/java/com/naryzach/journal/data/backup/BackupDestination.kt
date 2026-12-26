package com.naryzach.journal.data.backup

import java.io.File

data class RemoteBackup(
    val name: String,
    val sizeBytes: Long,
    val modifiedAt: Long,
    /** Destination-specific locator (a document Uri, or the file name on a WebDAV server). */
    val handle: String,
) {
    val isEncrypted get() = BackupNames.isEncrypted(name)
}

class BackupException(
    message: String,
    val kind: Kind = Kind.OTHER,
    cause: Throwable? = null,
) : Exception(message, cause) {
    enum class Kind { AUTH, NOT_FOUND, CERTIFICATE, NETWORK, OTHER }
}

/** Somewhere backups can be written to and read back from. */
interface BackupDestination {
    /** Short human description, e.g. the folder name or server host. */
    val description: String

    /** Verifies the destination works (reachable, credentials ok, writable). Returns a friendly detail line. */
    suspend fun test(): String

    suspend fun list(): List<RemoteBackup>
    suspend fun upload(name: String, file: File)
    suspend fun download(backup: RemoteBackup, target: File)
    suspend fun delete(backup: RemoteBackup)

    /** Clears away what uploads that broke off have left behind. */
    suspend fun removeUnfinished() {}
}

object BackupNames {
    private const val PREFIX = "journal-backup-"
    private const val ZIP = ".zip"
    private const val ENC = ".zip.enc"
    private const val UNFINISHED = ".tmp" // not .part: Nextcloud refuses names that end like that
    private const val UNFINISHED_1_1_4 = ".part"

    fun isBackup(name: String?): Boolean = name != null && name.startsWith(PREFIX) && (name.endsWith(ZIP) || name.endsWith(ENC))

    fun isEncrypted(name: String): Boolean = name.endsWith(ENC)

    /** What a backup is called until all of it has arrived, so that one that broke off is never taken for a backup. */
    fun unfinished(name: String): String = ".$name$UNFINISHED"

    fun isUnfinished(name: String): Boolean = name.startsWith(".$PREFIX") && (name.endsWith(UNFINISHED) || name.endsWith(UNFINISHED_1_1_4))

    fun forTimestamp(time: java.time.LocalDateTime, encrypted: Boolean): String =
        PREFIX + time.format(java.time.format.DateTimeFormatter.ofPattern("yyyyMMdd-HHmmss")) + if (encrypted) ENC else ZIP

    /** "2026-10-13 14:05:09" from a backup file name, for display. */
    fun label(name: String): String {
        val stamp = name.removePrefix(PREFIX).removeSuffix(ENC).removeSuffix(ZIP)
        return runCatching {
            val t = java.time.LocalDateTime.parse(stamp, java.time.format.DateTimeFormatter.ofPattern("yyyyMMdd-HHmmss"))
            t.format(java.time.format.DateTimeFormatter.ofPattern("MMM d, yyyy  h:mm a"))
        }.getOrDefault(stamp)
    }

    fun mimeFor(name: String) = if (isEncrypted(name)) "application/octet-stream" else "application/zip"
}
