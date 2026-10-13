package com.ryang.journal.data.io

import android.content.Context
import android.net.Uri
import androidx.documentfile.provider.DocumentFile
import androidx.room.withTransaction
import com.ryang.journal.core.BackupCrypto
import com.ryang.journal.core.DayOneEntry
import com.ryang.journal.core.DayOneImport
import com.ryang.journal.core.ExportEntry
import com.ryang.journal.core.ExportMedia
import com.ryang.journal.core.MarkdownExport
import com.ryang.journal.core.Md
import com.ryang.journal.core.NoteImport
import com.ryang.journal.core.TagNames
import com.ryang.journal.core.TextExport
import com.ryang.journal.data.JournalRepository
import com.ryang.journal.data.db.AppDatabase
import com.ryang.journal.data.db.AttachmentEntity
import com.ryang.journal.data.db.AttachmentKind
import com.ryang.journal.data.db.EntryEntity
import com.ryang.journal.data.db.EntryFilter
import com.ryang.journal.data.db.EntryTagEntity
import com.ryang.journal.data.db.JournalEntity
import com.ryang.journal.data.db.TemplateEntity
import com.ryang.journal.data.media.MediaFiles
import com.ryang.journal.data.settings.SettingsRepository
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import java.io.BufferedOutputStream
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.time.Instant
import java.time.ZoneId
import java.util.UUID
import java.util.zip.Deflater
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipOutputStream

/** The backup is encrypted and no (or the wrong) passphrase was supplied. */
class PassphraseRequired(val wrong: Boolean) : Exception(if (wrong) "That passphrase doesn't open this backup." else "This backup is encrypted. Enter its passphrase.")

/** Where the files of an import come from (a zip, a folder, a handful of picked files), keyed by relative path with '/' separators. */
class FileRef(val lastModified: Long, val open: () -> InputStream)

class DataManager(
    private val context: Context,
    private val db: AppDatabase,
    private val repo: JournalRepository,
    private val settings: SettingsRepository,
    private val appVersion: String,
) {
    private val media: MediaFiles get() = repo.media

    // ================================================================================================ export ===

    data class ArchiveSummary(val entries: Int, val media: Int)

    /** Writes a complete backup zip. Photos and voice notes are included when [includeMedia]. */
    suspend fun writeBackupZip(out: OutputStream, includeMedia: Boolean): ArchiveSummary = withContext(Dispatchers.IO) {
        val ids = db.entryDao().allIds()
        val allAttachments = db.attachmentDao().all()
        val mediaByEntry = allAttachments.filter { !includeMedia || media.exists(it.fileName) }.groupBy { it.entryId }
        val mediaNames = if (includeMedia) allAttachments.map { it.fileName }.filter { media.exists(it) }.distinct() else emptyList()
        val tagsByEntry = db.tagDao().all().groupBy({ it.entryId }, { it.tag })

        ZipOutputStream(BufferedOutputStream(out, 64 * 1024)).use { zip ->
            fun put(name: String, text: String) {
                zip.putNextEntry(ZipEntry(name))
                zip.write(text.toByteArray(Charsets.UTF_8))
                zip.closeEntry()
            }
            put(Archive.MANIFEST, Archive.json.encodeToString(ManifestDto.serializer(), ManifestDto(
                createdAt = System.currentTimeMillis(), appVersion = appVersion, entryCount = ids.size, mediaCount = mediaNames.size, includesMedia = includeMedia,
            )))
            put(Archive.JOURNALS, Archive.json.encodeToString(ListSerializer(JournalDto.serializer()),
                db.journalDao().all().map { JournalDto(it.id, it.name, it.color, it.sortOrder, it.createdAt) }))
            put(Archive.TEMPLATES, Archive.json.encodeToString(ListSerializer(TemplateDto.serializer()),
                db.templateDao().all().map { TemplateDto(it.id, it.name, it.title, it.body, it.tags, it.sortOrder) }))
            put(Archive.SETTINGS, Archive.json.encodeToString(MapSerializer(String.serializer(), String.serializer()), settings.snapshot()))

            if (includeMedia) {
                zip.setLevel(Deflater.NO_COMPRESSION) // photos and m4a are already compressed
                for (name in mediaNames) {
                    zip.putNextEntry(ZipEntry(Archive.MEDIA_DIR + name))
                    media.file(name).inputStream().use { it.copyTo(zip) }
                    zip.closeEntry()
                }
                zip.setLevel(Deflater.DEFAULT_COMPRESSION)
            }

            zip.putNextEntry(ZipEntry(Archive.ENTRIES))
            val writer = zip.bufferedWriter(Charsets.UTF_8)
            for (chunk in ids.chunked(200)) {
                for (e in db.entryDao().getMany(chunk).sortedBy { it.createdAt }) {
                    val dto = EntryDto(
                        id = e.id, journalId = e.journalId, title = e.title, body = e.body, createdAt = e.createdAt, zoneId = e.zoneId,
                        updatedAt = e.updatedAt, mood = e.mood, starred = e.starred, placeName = e.placeName, latitude = e.latitude,
                        longitude = e.longitude, weather = e.weather, deletedAt = e.deletedAt, tags = tagsByEntry[e.id].orEmpty(),
                        attachments = if (includeMedia) mediaByEntry[e.id].orEmpty().map {
                            AttachmentDto(it.id, it.kind, it.fileName, it.mime, it.sizeBytes, it.durationMs, it.width, it.height, it.caption, it.sortOrder, it.createdAt)
                        } else emptyList(),
                    )
                    writer.write(Archive.json.encodeToString(EntryDto.serializer(), dto))
                    writer.write("\n")
                }
            }
            writer.flush()
            zip.closeEntry()
        }
        ArchiveSummary(ids.size, mediaNames.size)
    }

    /** Checks a freshly written backup zip by reading it back: the manifest parses and every entry line decodes. */
    suspend fun verifyBackupZip(file: File): ArchiveSummary = withContext(Dispatchers.IO) {
        ZipFile(file).use { zip ->
            val manifest = zip.getEntry(Archive.MANIFEST)?.let { e -> zip.getInputStream(e).use { Archive.json.decodeFromString(ManifestDto.serializer(), it.reader().readText()) } }
                ?: throw ImportException("The backup file is missing its manifest.")
            var lines = 0
            zip.getEntry(Archive.ENTRIES)?.let { e ->
                zip.getInputStream(e).bufferedReader().useLines { seq -> seq.filter { it.isNotBlank() }.forEach { Archive.json.decodeFromString(EntryDto.serializer(), it); lines++ } }
            }
            if (lines != manifest.entryCount) throw ImportException("The backup file has $lines entries but should have ${manifest.entryCount}.")
            val media = zip.entries().asSequence().count { it.name.startsWith(Archive.MEDIA_DIR) && !it.isDirectory }
            if (media != manifest.mediaCount) throw ImportException("The backup file has $media photos and voice notes but should have ${manifest.mediaCount}.")
            ArchiveSummary(lines, media)
        }
    }

    /** Loads entries for an export: bodies, tags, journal names and attachments, oldest first. */
    suspend fun loadForExport(filter: EntryFilter): List<ExportEntry> = withContext(Dispatchers.IO) {
        val ids = repo.entriesOnce(filter.copy(ascending = true, limit = null)).map { it.id }
        loadForExport(ids)
    }

    suspend fun loadForExport(ids: List<String>): List<ExportEntry> = withContext(Dispatchers.IO) {
        val journals = db.journalDao().all().associateBy { it.id }
        val out = ArrayList<ExportEntry>(ids.size)
        for (chunk in ids.chunked(200)) {
            val entries = db.entryDao().getMany(chunk).associateBy { it.id }
            val tags = db.tagDao().all().filter { it.entryId in entries }.groupBy({ it.entryId }, { it.tag })
            val atts = db.attachmentDao().ofEntries(chunk).groupBy { it.entryId }
            for (id in chunk) {
                val e = entries[id] ?: continue
                val a = atts[id].orEmpty().filter { media.exists(it.fileName) }
                out.add(ExportEntry(
                    id = e.id, title = e.title, body = e.body, createdAt = e.createdAt, zoneId = e.zoneId,
                    journal = journals[e.journalId]?.name.orEmpty(), tags = tags[id].orEmpty(), mood = e.mood, starred = e.starred,
                    place = e.placeName, weather = e.weather,
                    photos = a.filter { it.kind == AttachmentKind.PHOTO }.map { ExportMedia(it.fileName, it.fileName, it.caption) },
                    audio = a.filter { it.kind == AttachmentKind.AUDIO }.map { ExportMedia(it.fileName, it.fileName, it.caption) },
                ))
            }
        }
        out
    }

    /** One .md file per entry (named by date and title) plus the pictures in attachments/, as a zip. */
    suspend fun writeMarkdownZip(out: OutputStream, entries: List<ExportEntry>): Int = withContext(Dispatchers.IO) {
        val used = HashSet<String>()
        val mediaWritten = HashSet<String>()
        ZipOutputStream(BufferedOutputStream(out, 64 * 1024)).use { zip ->
            for (e in entries) {
                var name = MarkdownExport.fileName(e)
                var n = 2
                while (!used.add(name)) name = MarkdownExport.fileName(e).removeSuffix(".md") + "-${n++}.md"
                zip.putNextEntry(ZipEntry(name))
                zip.write(MarkdownExport.render(e).toByteArray(Charsets.UTF_8))
                zip.closeEntry()
                for (m in e.photos + e.audio) {
                    if (!mediaWritten.add(m.exportName)) continue
                    val f = media.fileOrNull(m.storedName)?.takeIf { it.exists() } ?: continue
                    zip.setLevel(Deflater.NO_COMPRESSION)
                    zip.putNextEntry(ZipEntry("attachments/${m.exportName}"))
                    f.inputStream().use { it.copyTo(zip) }
                    zip.closeEntry()
                }
            }
        }
        entries.size
    }

    suspend fun writeText(out: OutputStream, entries: List<ExportEntry>) = withContext(Dispatchers.IO) {
        out.bufferedWriter(Charsets.UTF_8).use { it.write(TextExport.renderAll(entries)) }
    }

    // ================================================================================================ import ===

    /**
     * Imports whatever the file is: a Journal backup (zip, optionally encrypted), a Day One export (json or zip),
     * a zip of Markdown / text notes, or a single note. [passphrase] opens an encrypted backup.
     */
    suspend fun importAny(open: () -> InputStream, mode: ImportMode, nameHint: String = "", passphrase: String? = null, defaultJournalId: String? = null): ImportReport =
        withContext(Dispatchers.IO) {
            val temp = File.createTempFile("import", ".bin", context.cacheDir)
            val plain = File.createTempFile("import", ".dat", context.cacheDir)
            try {
                open().use { src -> temp.outputStream().use { src.copyTo(it) } }
                val head = readHead(temp, BackupCrypto.headerSize)
                val source: File
                if (BackupCrypto.isEncrypted(head)) {
                    if (passphrase.isNullOrEmpty()) throw PassphraseRequired(wrong = false)
                    try {
                        temp.inputStream().buffered().use { i -> plain.outputStream().buffered().use { o -> BackupCrypto.decrypt(i, o, passphrase) } }
                    } catch (e: com.ryang.journal.core.WrongPassphraseException) {
                        throw PassphraseRequired(wrong = true)
                    } catch (e: com.ryang.journal.core.CorruptBackupException) {
                        throw ImportException(e.message ?: "That backup is damaged.")
                    }
                    source = plain
                } else source = temp

                val isZip = readHead(source, 4).let { it.size == 4 && it[0] == 'P'.code.toByte() && it[1] == 'K'.code.toByte() }
                val journalId = defaultJournalId ?: repo.ensureDefaults()
                if (isZip) importZip(source, mode, journalId)
                else {
                    val text = source.readText(Charsets.UTF_8)
                    when {
                        DayOneImport.looksLikeDayOne(text) -> importDayOne(DayOneImport.parse(text), emptyMap(), "Journal", journalId)
                        nameHint.endsWith(".json", true) -> throw ImportException("That JSON file isn't a Day One export.")
                        else -> importNotes(mapOf(nameHint.ifBlank { "note.md" } to FileRef(System.currentTimeMillis()) { text.byteInputStream() }), journalId)
                    }
                }
            } finally {
                temp.delete(); plain.delete()
            }
        }

    private suspend fun importZip(file: File, mode: ImportMode, journalId: String): ImportReport {
        ZipFile(file).use { zip ->
            if (zip.getEntry(Archive.MANIFEST) != null) return importArchive(zip, mode)
            val files = zip.entries().asSequence().filter { !it.isDirectory }.associate { ze -> ze.name.trimStart('/') to FileRef(ze.time) { zip.getInputStream(ze) } }
            // Day One: a .json at the top level with an "entries" array, media in photos/ and audios/
            val jsons = files.filterKeys { it.endsWith(".json", true) && !it.contains('/') }
            val dayOne = jsons.filter { (_, ref) -> ref.open().use { s -> DayOneImport.looksLikeDayOne(String(readUpTo(s, 4000), Charsets.UTF_8)) } }
            if (dayOne.isNotEmpty()) {
                var total = ImportReport()
                for ((name, ref) in dayOne) {
                    val entries = DayOneImport.parse(ref.open().use { it.readBytes().toString(Charsets.UTF_8) })
                    total += importDayOne(entries, files, name.removeSuffix(".json").removeSuffix(".JSON"), journalId)
                }
                return total
            }
            return importNotes(files, journalId)
        }
    }

    /** Imports a whole folder the person picked: every .md / .txt in it and below, with the pictures they link to. */
    suspend fun importFolder(root: Uri, journalId: String? = null): ImportReport = withContext(Dispatchers.IO) {
        val tree = DocumentFile.fromTreeUri(context, root) ?: throw ImportException("Couldn't open that folder.")
        val files = LinkedHashMap<String, FileRef>()
        fun walk(dir: DocumentFile, prefix: String) {
            for (f in dir.listFiles()) {
                val name = f.name ?: continue
                if (f.isDirectory) { if (!name.startsWith(".")) walk(f, "$prefix$name/") }
                else files["$prefix$name"] = FileRef(f.lastModified()) { context.contentResolver.openInputStream(f.uri) ?: throw ImportException("Couldn't read $name.") }
            }
        }
        walk(tree, "")
        importNotes(files, journalId ?: repo.ensureDefaults())
    }

    // ---- Journal backup -------------------------------------------------------------------------------

    private suspend fun importArchive(zip: ZipFile, mode: ImportMode): ImportReport {
        val json = Archive.json
        val manifest = zip.getInputStream(zip.getEntry(Archive.MANIFEST)).use { json.decodeFromString(ManifestDto.serializer(), it.reader().readText()) }
        if (manifest.format > Archive.FORMAT) throw ImportException("This backup was made by a newer version of Journal. Update the app to read it.")
        val warnings = ArrayList<String>()

        val copied = HashSet<String>()
        if (manifest.includesMedia) {
            for (ze in zip.entries()) {
                if (ze.isDirectory || !ze.name.startsWith(Archive.MEDIA_DIR)) continue
                val name = ze.name.removePrefix(Archive.MEDIA_DIR)
                if (!MediaFiles.isSafeName(name)) { warnings.add("Skipped a file with an unsafe name."); continue }
                zip.getInputStream(ze).use { media.copyIn(name, it) }
                copied.add(name)
            }
        }
        fun <T> readJson(name: String, ser: kotlinx.serialization.KSerializer<T>): T? =
            zip.getEntry(name)?.let { e -> zip.getInputStream(e).use { json.decodeFromString(ser, it.reader().readText()) } }

        val journals = readJson(Archive.JOURNALS, ListSerializer(JournalDto.serializer())).orEmpty()
        val templates = readJson(Archive.TEMPLATES, ListSerializer(TemplateDto.serializer())).orEmpty()
        val savedSettings = readJson(Archive.SETTINGS, MapSerializer(String.serializer(), String.serializer())).orEmpty()
        val hadEntries = db.entryDao().allIds().isNotEmpty()

        var added = 0; var updated = 0; var skipped = 0
        db.withTransaction {
            if (mode == ImportMode.REPLACE) {
                db.journalDao().deleteAll() // entries, tags and attachments go with it (foreign keys)
                db.entryDao().deleteAll()
                db.templateDao().deleteAll()
            }
            val haveJournals = db.journalDao().all().map { it.id }.toMutableSet()
            for (j in journals) {
                if (j.id in haveJournals) continue
                db.journalDao().upsert(JournalEntity(j.id, j.name, j.color, j.sortOrder, j.createdAt))
                haveJournals.add(j.id)
            }
            val haveTemplates = db.templateDao().all().map { it.id }.toSet()
            for (t in templates) if (t.id !in haveTemplates) db.templateDao().upsert(TemplateEntity(t.id, t.name, t.title, t.body, t.tags, t.sortOrder))

            var fallback = haveJournals.firstOrNull()
            val existing = db.entryDao().idsWithUpdated().associate { it.id to it.updatedAt }
            zip.getEntry(Archive.ENTRIES)?.let { entry ->
                zip.getInputStream(entry).bufferedReader(Charsets.UTF_8).useLines { lines ->
                    for (line in lines) {
                        if (line.isBlank()) continue
                        val dto = try { json.decodeFromString(EntryDto.serializer(), line) } catch (e: Exception) {
                            if (warnings.size < 5) warnings.add("Skipped one entry that couldn't be read.")
                            continue
                        }
                        val have = existing[dto.id]
                        if (have != null && dto.updatedAt <= have) { skipped++; continue }
                        if (dto.journalId !in haveJournals && fallback == null) {
                            val j = JournalEntity(UUID.randomUUID().toString(), "Imported", JournalRepository.JOURNAL_COLORS[0], 0, System.currentTimeMillis())
                            db.journalDao().upsert(j)
                            haveJournals.add(j.id); fallback = j.id
                        }
                        val target = if (dto.journalId in haveJournals) dto.journalId else fallback!!
                        writeEntryDto(dto.copy(journalId = target), manifest.includesMedia, copied)
                        if (have == null) added++ else updated++
                    }
                }
            }
        }
        if (mode == ImportMode.REPLACE) media.sweep(db.attachmentDao().allFileNames().toSet(), olderThanMs = 0)
        if (mode == ImportMode.REPLACE || !hadEntries) settings.restoreSnapshot(savedSettings)
        return ImportReport(added, updated, skipped, copied.size, warnings)
    }

    private suspend fun writeEntryDto(dto: EntryDto, withAttachments: Boolean, copied: Set<String>) {
        val zone = runCatching { ZoneId.of(dto.zoneId) }.getOrDefault(ZoneId.systemDefault())
        val at = Instant.ofEpochMilli(dto.createdAt).atZone(zone)
        db.entryDao().upsert(EntryEntity(
            id = dto.id, journalId = dto.journalId, title = dto.title, body = dto.body, createdAt = dto.createdAt, zoneId = zone.id,
            dayEpoch = at.toLocalDate().toEpochDay(), hour = at.hour, updatedAt = dto.updatedAt, mood = dto.mood.coerceIn(0, 5), starred = dto.starred,
            wordCount = Md.wordCount(dto.title + "\n" + dto.body), placeName = dto.placeName, latitude = dto.latitude, longitude = dto.longitude,
            weather = dto.weather, deletedAt = dto.deletedAt,
        ))
        db.tagDao().clear(dto.id)
        db.tagDao().insertAll(dto.tags.map(TagNames::normalize).filter { it.isNotEmpty() }.distinct().map { EntryTagEntity(dto.id, it) })
        if (withAttachments) {
            val atts = dto.attachments.filter { MediaFiles.isSafeName(it.fileName) && (it.fileName in copied || media.exists(it.fileName)) }
            if (atts.isEmpty()) db.attachmentDao().deleteOf(dto.id) else db.attachmentDao().deleteExcept(dto.id, atts.map { it.id })
            db.attachmentDao().upsertAll(atts.mapIndexed { i, a ->
                AttachmentEntity(a.id, dto.id, a.kind, a.fileName, a.mime, a.sizeBytes, a.durationMs, a.width, a.height, a.caption, i, a.createdAt)
            })
        }
    }

    // ---- Day One --------------------------------------------------------------------------------------

    private suspend fun importDayOne(entries: List<DayOneEntry>, files: Map<String, FileRef>, journalName: String, fallbackJournal: String): ImportReport {
        if (entries.isEmpty()) throw ImportException("No entries were found in that Day One export.")
        val journalId = findOrCreateJournal(journalName.ifBlank { "Journal" }, fallbackJournal)
        val byLower = files.mapKeys { it.key.lowercase() }
        var added = 0; var skipped = 0; var mediaCount = 0
        val existing = db.entryDao().allIds().toHashSet()
        for (d in entries) {
            val id = "dayone-${d.uuid}"
            if (id in existing) { skipped++; continue }
            val atts = ArrayList<AttachmentEntity>()
            for (p in d.photos) {
                val ref = byLower["photos/${p.md5}.${p.extension}".lowercase()] ?: byLower.entries.firstOrNull { it.key.startsWith("photos/${p.md5.lowercase()}.") }?.value ?: continue
                val temp = File.createTempFile("dayone", ".img", context.cacheDir)
                try {
                    ref.open().use { src -> temp.outputStream().use { src.copyTo(it) } }
                    val m = media.importPhoto(Uri.fromFile(temp)) ?: continue
                    atts.add(AttachmentEntity(UUID.randomUUID().toString(), id, AttachmentKind.PHOTO, m.fileName, m.mime, m.sizeBytes, 0, m.width, m.height, "", atts.size, d.createdAt))
                    mediaCount++
                } finally { temp.delete() }
            }
            for (a in d.audios) {
                val ref = byLower.entries.firstOrNull { it.key.startsWith("audios/${a.md5.lowercase()}.") }?.value ?: continue
                val name = "${UUID.randomUUID()}.m4a"
                ref.open().use { media.copyIn(name, it) }
                atts.add(AttachmentEntity(UUID.randomUUID().toString(), id, AttachmentKind.AUDIO, name, "audio/mp4", media.file(name).length(), a.durationMs, 0, 0, "", atts.size, d.createdAt))
                mediaCount++
            }
            val zone = d.zoneId ?: ZoneId.systemDefault().id
            repo.save(
                com.ryang.journal.data.EntryDraft(
                    id = id, journalId = journalId, title = d.title, body = d.body, createdAt = d.createdAt, zoneId = zone, mood = 0, starred = d.starred,
                    placeName = d.place, latitude = d.latitude, longitude = d.longitude, weather = d.weather, tags = d.tags, attachments = atts,
                ),
                now = d.modifiedAt,
            )
            added++
        }
        return ImportReport(added = added, skipped = skipped, media = mediaCount)
    }

    private suspend fun findOrCreateJournal(name: String, fallbackId: String): String {
        val all = db.journalDao().all()
        all.firstOrNull { it.name.equals(name, ignoreCase = true) }?.let { return it.id }
        return repo.createJournal(name, JournalRepository.JOURNAL_COLORS[all.size % JournalRepository.JOURNAL_COLORS.size]).id
    }

    // ---- Markdown / text notes ------------------------------------------------------------------------

    private suspend fun importNotes(files: Map<String, FileRef>, defaultJournalId: String): ImportReport {
        val notes = files.filterKeys { k -> k.substringAfterLast('.', "").lowercase().let { it == "md" || it == "markdown" || it == "txt" } }
        if (notes.isEmpty()) throw ImportException("No notes (.md or .txt files) or backups were found in that import.")
        val journalCache = HashMap<String, String>()
        val existing = db.entryDao().allIds().toHashSet()
        var added = 0; var skipped = 0; var mediaCount = 0
        val warnings = ArrayList<String>()
        for ((path, ref) in notes.entries.sortedBy { it.key }) {
            val text = runCatching { ref.open().use { it.readBytes().toString(Charsets.UTF_8) } }.getOrElse { warnings.add("Couldn't read $path."); null } ?: continue
            if (text.isBlank()) continue
            val note = NoteImport.parse(path, text, ref.lastModified.takeIf { it > 0 } ?: System.currentTimeMillis())
            val created = note.createdAt ?: System.currentTimeMillis()
            val id = note.id ?: NoteImport.stableId("note-", path, created, note.body.take(300))
            if (id in existing) { skipped++; continue }
            val journalId = note.journal?.let { n -> journalCache.getOrPut(n.lowercase()) { findOrCreateJournal(n, defaultJournalId) } } ?: defaultJournalId

            var body = note.body
            val atts = ArrayList<AttachmentEntity>()
            val dir = path.substringBeforeLast('/', "")
            for (r in NoteImport.mediaRefs(body)) {
                val rel = java.net.URLDecoder.decode(r.path, "UTF-8").removePrefix("./")
                val target = resolve(dir, rel)
                val mref = files[target] ?: files.entries.firstOrNull { it.key.equals(target, true) }?.value ?: continue
                if (r.isImage) {
                    val temp = File.createTempFile("note", ".img", context.cacheDir)
                    try {
                        mref.open().use { s -> temp.outputStream().use { s.copyTo(it) } }
                        val m = media.importPhoto(Uri.fromFile(temp)) ?: continue
                        atts.add(AttachmentEntity(UUID.randomUUID().toString(), id, AttachmentKind.PHOTO, m.fileName, m.mime, m.sizeBytes, 0, m.width, m.height, "", atts.size, created))
                    } finally { temp.delete() }
                } else {
                    val ext = rel.substringAfterLast('.', "m4a").lowercase()
                    val name = "${UUID.randomUUID()}.$ext"
                    mref.open().use { media.copyIn(name, it) }
                    atts.add(AttachmentEntity(UUID.randomUUID().toString(), id, AttachmentKind.AUDIO, name, "audio/*", media.file(name).length(), 0, 0, 0, "", atts.size, created))
                }
                body = body.replace(r.fullMatch, "")
                mediaCount++
            }
            body = body.replace(Regex("\\n{3,}"), "\n\n").trim()
            repo.save(
                com.ryang.journal.data.EntryDraft(
                    id = id, journalId = journalId, title = note.title, body = body, createdAt = created, zoneId = note.zoneId ?: ZoneId.systemDefault().id,
                    mood = note.mood, starred = note.starred, placeName = note.place, latitude = null, longitude = null, weather = note.weather,
                    tags = note.tags, attachments = atts,
                ),
                now = System.currentTimeMillis(),
            )
            added++
        }
        return ImportReport(added = added, skipped = skipped, media = mediaCount, warnings = warnings.take(5))
    }

    private fun readHead(file: File, n: Int): ByteArray = file.inputStream().use { readUpTo(it, n) }

    private fun readUpTo(input: InputStream, n: Int): ByteArray {
        val buf = ByteArray(n)
        var got = 0
        while (got < n) {
            val r = input.read(buf, got, n - got)
            if (r < 0) break
            got += r
        }
        return buf.copyOf(got)
    }

    /** Resolves a relative link against the folder [dir] of the note, handling "../". */
    private fun resolve(dir: String, rel: String): String {
        val parts = ArrayList<String>()
        if (dir.isNotEmpty()) parts.addAll(dir.split('/'))
        for (seg in rel.split('/')) when (seg) { "", "." -> {}; ".." -> if (parts.isNotEmpty()) parts.removeAt(parts.lastIndex); else -> parts.add(seg) }
        return parts.joinToString("/")
    }
}
