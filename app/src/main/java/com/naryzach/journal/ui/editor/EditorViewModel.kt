package com.naryzach.journal.ui.editor

import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.naryzach.journal.AppContainer
import com.naryzach.journal.Incoming
import com.naryzach.journal.core.EntryTemplate
import com.naryzach.journal.core.MdEdit
import com.naryzach.journal.core.Md
import com.naryzach.journal.core.TagNames
import com.naryzach.journal.core.Templates
import com.naryzach.journal.core.TextEdit
import com.naryzach.journal.core.UndoStack
import com.naryzach.journal.core.Weather
import com.naryzach.journal.data.EntryDraft
import com.naryzach.journal.data.db.AttachmentEntity
import com.naryzach.journal.data.db.AttachmentKind
import com.naryzach.journal.data.db.JournalEntity
import com.naryzach.journal.data.db.TagCount
import com.naryzach.journal.data.db.PersonCount
import com.naryzach.journal.data.media.ImportedMedia
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.util.Locale
import java.util.UUID

enum class SaveStatus { IDLE, DIRTY, SAVED }

class EditorViewModel(
    private val c: AppContainer,
    private val entryId: String,
    private val journalHint: String?,
    private val dayHint: Long?,
    private val promptHint: String?,
    private val templateId: String?,
    private val shared: Boolean,
) : ViewModel() {
    var loaded by mutableStateOf(false)
        private set
    val id: String = if (entryId == NEW) UUID.randomUUID().toString() else entryId
    val isNew = entryId == NEW

    var journalId by mutableStateOf("")
    var title by mutableStateOf("")
    var body by mutableStateOf(TextFieldValue(""))
    var createdAt by mutableLongStateOf(System.currentTimeMillis())
    var zoneId by mutableStateOf(ZoneId.systemDefault().id)
    var mood by mutableIntStateOf(0)
    var starred by mutableStateOf(false)
    var placeName by mutableStateOf("")
    var latitude by mutableStateOf<Double?>(null)
    var longitude by mutableStateOf<Double?>(null)
    var weather by mutableStateOf("")
    var tags by mutableStateOf(listOf<String>())
    var people by mutableStateOf(listOf<String>())
    var attachments by mutableStateOf(listOf<AttachmentEntity>())

    var status by mutableStateOf(SaveStatus.IDLE)
        private set
    var canUndo by mutableStateOf(false)
        private set
    var canRedo by mutableStateOf(false)
        private set
    var locating by mutableStateOf(false)
        private set
    var message by mutableStateOf<String?>(null)

    /** A short line for the top bar when what was just written completed a habit that is linked to journaling. */
    var habitNote by mutableStateOf<String?>(null)
        private set
    private var habitNoteJob: Job? = null

    /** Set while a voice note is being recorded: elapsed milliseconds, refreshed about every 200 ms. */
    var recordingMs by mutableLongStateOf(-1L)
        private set
    val isRecording get() = recordingMs >= 0

    val journals: StateFlow<List<JournalEntity>> = c.repo.journals.stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())
    val tagCounts: StateFlow<List<TagCount>> = c.repo.tagCounts.stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())
    val peopleCounts: StateFlow<List<PersonCount>> = c.repo.peopleCounts.stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())
    val templates = c.repo.templates.stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    private var persisted = false
    /** False until the person changes something: a template or prompt that was only pre-filled is not worth saving. */
    private var userChanged = false
    private var existed = false
    private var updatedAt = 0L
    private val saveMutex = Mutex()
    private var saveJob: Job? = null
    private var undoJob: Job? = null
    private val undo = UndoStack()

    init {
        // a habit that is linked to journaling just became complete because of what is written here: say so once, quietly,
        // in the top bar where "Saved" is (a snackbar would sit on top of the line being typed)
        viewModelScope.launch {
            c.habits.journalCompleted.collect { h ->
                habitNote = "${h.icon.ifBlank { "✓" }} ${h.name} is done for today"
                habitNoteJob?.cancel()
                habitNoteJob = launch { delay(HABIT_NOTE_MS); habitNote = null }
            }
        }
        viewModelScope.launch {
            val settings = c.settings.current()
            if (!isNew) {
                val d = c.repo.load(id)
                if (d != null) {
                    apply(d)
                    persisted = true; existed = true; updatedAt = d.updatedAt
                }
            }
            if (!persisted) {
                journalId = c.repo.ensureDefaults(journalHint ?: settings.defaultJournalId)
                if (journalHint != null && c.repo.journalsOnce().any { it.id == journalHint }) journalId = journalHint
                dayHint?.let { day ->
                    val time = java.time.LocalTime.now()
                    createdAt = LocalDate.ofEpochDay(day).atTime(if (day == LocalDate.now().toEpochDay()) time else java.time.LocalTime.NOON)
                        .atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
                }
                if (templateId != null) c.repo.template(templateId)?.let { applyTemplate(it, fromUser = false) }
                if (promptHint != null) setBodyText("> $promptHint\n\n")
                if (shared) (c.incoming.value as? Incoming.Share)?.let { s ->
                    c.incoming.value = null
                    title = s.content.subject
                    setBodyText(s.content.text)
                    attachments = s.content.photos.mapIndexed { i, m -> photoAttachment(m, i) }
                    if (body.text.isNotBlank() || attachments.isNotEmpty() || title.isNotBlank()) touched()
                }
            }
            undo.reset(body.text)
            loaded = true
        }
    }

    private fun apply(d: EntryDraft) {
        journalId = d.journalId; title = d.title; body = TextFieldValue(d.body, TextRange(d.body.length)); createdAt = d.createdAt; zoneId = d.zoneId
        mood = d.mood; starred = d.starred; placeName = d.placeName; latitude = d.latitude; longitude = d.longitude; weather = d.weather
        tags = d.tags; people = d.people; attachments = d.attachments
    }

    private fun setBodyText(text: String) { body = TextFieldValue(text, TextRange(text.length)) }

    val date: LocalDate get() = Instant.ofEpochMilli(createdAt).atZone(zone()).toLocalDate()
    fun zone(): ZoneId = runCatching { ZoneId.of(zoneId) }.getOrDefault(ZoneId.systemDefault())

    fun currentDraft() = EntryDraft(
        id = id, journalId = journalId, title = title, body = body.text, createdAt = createdAt, zoneId = zoneId, mood = mood, starred = starred,
        placeName = placeName, latitude = latitude, longitude = longitude, weather = weather, tags = tags, people = people, attachments = attachments,
    )

    val wordCount get() = Md.wordCount(title + "\n" + body.text)

    // ---- saving --------------------------------------------------------------------------------------------

    private fun touched() {
        userChanged = true
        status = SaveStatus.DIRTY
        scheduleSave()
    }

    private fun scheduleSave() {
        saveJob?.cancel()
        saveJob = viewModelScope.launch { delay(AUTOSAVE_MS); saveNow() }
    }

    private suspend fun saveNow() = saveMutex.withLock {
        if (!loaded) return@withLock
        val d = currentDraft()
        if ((d.isBlank || !userChanged) && !persisted) { status = SaveStatus.IDLE; return@withLock }
        val now = System.currentTimeMillis()
        c.repo.save(d, now)
        persisted = true; updatedAt = now
        status = SaveStatus.SAVED
    }

    /** Saves right now even if the screen is about to disappear: it runs in the app's scope, not the ViewModel's. */
    fun flushAsync() {
        saveJob?.cancel()
        c.appScope.launch { finishUp() }
    }

    /** Writes the final state; an entry emptied out completely is removed rather than kept as a blank. */
    private suspend fun finishUp() = saveMutex.withLock {
        if (!loaded) return@withLock
        val d = currentDraft()
        if (!userChanged) return@withLock // opened and closed without a change: don't touch the entry (or its backup fingerprint)
        if (d.isBlank) {
            if (persisted) {
                if (existed) c.repo.trash(listOf(id)) else c.repo.deleteForever(listOf(id))
                persisted = false
            }
            return@withLock
        }
        c.repo.save(d, System.currentTimeMillis())
        persisted = true
        status = SaveStatus.SAVED
    }

    fun close(onDone: () -> Unit) {
        saveJob?.cancel()
        if (isRecording) cancelRecording()
        viewModelScope.launch { finishUp(); onDone() }
    }

    fun discardOrTrash(onDone: () -> Unit) {
        saveJob?.cancel()
        if (isRecording) cancelRecording()
        viewModelScope.launch {
            saveMutex.withLock {
                if (persisted) c.repo.trash(listOf(id))
                else attachments.forEach { c.media.delete(it.fileName) }
                persisted = false
            }
            onDone()
        }
    }

    override fun onCleared() {
        if (isRecording) c.recorder.cancel()
    }

    // ---- text ----------------------------------------------------------------------------------------------

    fun onTitleChange(t: String) { if (t != title) { title = t.replace("\n", " "); touched() } }

    fun onBodyChange(v: TextFieldValue) {
        val old = body
        var next = v
        // Enter at the end of a list item starts the next item (or ends the list when the item was empty)
        if (v.text.length == old.text.length + 1 && v.selection.collapsed && v.selection.start > 0 && v.text[v.selection.start - 1] == '\n') {
            MdEdit.continueList(v.text, v.selection.start)?.let { next = TextFieldValue(it.text, TextRange(it.selStart, it.selEnd)) }
        }
        body = next
        if (next.text != old.text) { rememberForUndo(); touched() }
    }

    private fun rememberForUndo() {
        undoJob?.cancel()
        undoJob = viewModelScope.launch { delay(UNDO_PAUSE_MS); undo.push(body.text); syncUndo() }
    }

    private fun syncUndo() { canUndo = undo.canUndo; canRedo = undo.canRedo }

    fun undo() {
        undoJob?.cancel(); undo.push(body.text)
        undo.undo()?.let { setBodyText(it); touched() }
        syncUndo()
    }

    fun redo() {
        undo.redo()?.let { setBodyText(it); touched() }
        syncUndo()
    }

    private fun edit(op: (String, Int, Int) -> TextEdit) {
        val s = body.selection
        val r = op(body.text, s.start, s.end)
        body = TextFieldValue(r.text, TextRange(r.selStart, r.selEnd))
        undoJob?.cancel(); undo.push(r.text); syncUndo()
        touched()
    }

    fun bold() = edit { t, s, e -> MdEdit.wrap(t, s, e, "**") }
    fun italic() = edit { t, s, e -> MdEdit.wrap(t, s, e, "*") }
    fun heading() = edit { t, s, _ -> MdEdit.cycleHeading(t, s) }
    fun bullets() = edit { t, s, e -> MdEdit.prefixLines(t, s, e, "- ") }
    fun numbered() = edit { t, s, e -> MdEdit.prefixLines(t, s, e, "1. ") }
    fun checklist() = edit { t, s, e -> MdEdit.prefixLines(t, s, e, "- [ ] ") }
    fun quote() = edit { t, s, e -> MdEdit.prefixLines(t, s, e, "> ") }
    fun link() = edit { t, s, e -> MdEdit.link(t, s, e) }

    fun insertText(text: String) = edit { t, s, e -> MdEdit.insertAtCursor(t, s, e, text) }

    /** Puts a writing prompt at the top of the entry as a quote. */
    fun usePrompt(prompt: String) {
        val quote = "> $prompt\n\n"
        val sel = body.selection
        val text = quote + body.text
        body = TextFieldValue(text, TextRange(sel.start + quote.length, sel.end + quote.length))
        undoJob?.cancel(); undo.push(text); syncUndo(); touched()
    }

    fun applyTemplate(t: EntryTemplate, fromUser: Boolean = true) {
        val at = LocalDateTime.ofInstant(Instant.ofEpochMilli(createdAt), zone())
        val filledBody = Templates.fill(t.body, at)
        if (title.isBlank()) title = Templates.fill(t.title, at)
        val text = if (body.text.isBlank()) filledBody else body.text.trimEnd() + "\n\n" + filledBody
        body = TextFieldValue(text, TextRange(text.length))
        tags = (tags + t.tags).distinct()
        if (fromUser) { undoJob?.cancel(); undo.push(text); syncUndo(); touched() }
    }

    // ---- metadata ------------------------------------------------------------------------------------------

    fun chooseMood(level: Int) { mood = level; touched() }
    fun toggleStar() { starred = !starred; touched() }
    fun setJournal(id: String) { journalId = id; touched() }

    fun setDay(epochDay: Long) {
        val z = zone()
        val time = Instant.ofEpochMilli(createdAt).atZone(z).toLocalTime()
        createdAt = LocalDate.ofEpochDay(epochDay).atTime(time).atZone(z).toInstant().toEpochMilli()
        touched()
    }

    fun setTime(hour: Int, minute: Int) {
        val z = zone()
        val day = Instant.ofEpochMilli(createdAt).atZone(z).toLocalDate()
        createdAt = day.atTime(hour, minute).atZone(z).toInstant().toEpochMilli()
        touched()
    }

    fun addTags(raw: String) {
        val add = TagNames.parse(raw)
        if (add.isEmpty()) return
        tags = (tags + add).distinct(); touched()
    }

    fun removeTag(tag: String) { tags = tags - tag; touched() }

    fun addPeople(raw: String) {
        val add = TagNames.parse(raw)
        if (add.isEmpty()) return
        people = (people + add).distinct(); touched()
    }

    fun removePerson(person: String) { people = people - person; touched() }

    fun clearPlace() { placeName = ""; latitude = null; longitude = null; weather = ""; touched() }

    /** Finds where the phone is, names the place, and (when the person turned it on) adds the weather there. */
    fun addLocation() {
        if (locating) return
        locating = true
        viewModelScope.launch {
            val place = c.places.current()
            if (place == null) message = "Couldn't find your location. Is location switched on?"
            else {
                placeName = place.name; latitude = place.latitude; longitude = place.longitude
                if (c.settings.current().weatherLookup) {
                    c.weather.current(place.latitude, place.longitude, Weather.usesFahrenheit(Locale.getDefault().country))?.let { weather = it }
                }
                touched()
            }
            locating = false
        }
    }

    // ---- attachments ---------------------------------------------------------------------------------------

    private fun photoAttachment(m: ImportedMedia, order: Int) = AttachmentEntity(
        UUID.randomUUID().toString(), id, AttachmentKind.PHOTO, m.fileName, m.mime, m.sizeBytes, 0, m.width, m.height, "", order, System.currentTimeMillis(),
    )

    fun addPhotos(uris: List<Uri>) {
        viewModelScope.launch {
            var failed = 0
            for (u in uris) {
                val m = c.media.importPhoto(u)
                if (m == null) failed++ else attachments = attachments + photoAttachment(m, attachments.size)
            }
            if (failed > 0) message = if (failed == 1) "Couldn't add that picture." else "Couldn't add $failed pictures."
            touched()
        }
    }

    fun addCameraPhoto(file: File) {
        viewModelScope.launch {
            val m = c.media.importPhoto(Uri.fromFile(file))
            file.delete()
            if (m == null) message = "Couldn't read the photo." else { attachments = attachments + photoAttachment(m, attachments.size); touched() }
        }
    }

    fun removeAttachment(attId: String) {
        attachments = attachments.filter { it.id != attId }
        touched()
    }

    // ---- voice notes ---------------------------------------------------------------------------------------

    private var ticker: Job? = null

    fun startRecording(): Boolean {
        if (!c.recorder.start()) { message = "Couldn't start recording."; return false }
        recordingMs = 0
        val t0 = System.currentTimeMillis()
        ticker = viewModelScope.launch { while (true) { recordingMs = System.currentTimeMillis() - t0; delay(200) } }
        return true
    }

    fun stopRecording() {
        ticker?.cancel(); recordingMs = -1
        val r = c.recorder.stop()
        if (r == null) { message = "That recording was too short."; return }
        attachments = attachments + AttachmentEntity(
            UUID.randomUUID().toString(), id, AttachmentKind.AUDIO, r.file.name, "audio/mp4", r.file.length(), r.durationMs, 0, 0, "", attachments.size, System.currentTimeMillis(),
        )
        touched()
    }

    fun cancelRecording() {
        ticker?.cancel(); recordingMs = -1
        c.recorder.cancel()
    }

    companion object {
        const val NEW = "new"
        private const val AUTOSAVE_MS = 800L
        private const val UNDO_PAUSE_MS = 700L
        private const val HABIT_NOTE_MS = 5000L
    }
}
