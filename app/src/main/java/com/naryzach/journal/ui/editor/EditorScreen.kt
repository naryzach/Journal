package com.naryzach.journal.ui.editor

import android.Manifest
import android.content.pm.PackageManager
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.FormatListBulleted
import androidx.compose.material.icons.automirrored.filled.Redo
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.automirrored.filled.Label
import androidx.compose.material.icons.filled.AddPhotoAlternate
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Checklist
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.EmojiEmotions
import androidx.compose.material.icons.filled.FormatBold
import androidx.compose.material.icons.filled.FormatItalic
import androidx.compose.material.icons.filled.FormatListNumbered
import androidx.compose.material.icons.filled.FormatQuote
import androidx.compose.material.icons.filled.Lightbulb
import androidx.compose.material.icons.filled.Link
import androidx.compose.material.icons.filled.Mic
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.MyLocation
import androidx.compose.material.icons.automirrored.filled.NoteAdd
import androidx.compose.material.icons.filled.PhotoCamera
import androidx.compose.material.icons.filled.Place
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.Title
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.AssistChip
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.journal.core.EntryTemplate
import com.naryzach.journal.core.MOOD_NAMES
import com.naryzach.journal.core.Prompts
import com.naryzach.journal.data.db.AttachmentKind
import com.naryzach.journal.ui.components.AudioRow
import com.naryzach.journal.ui.components.ColorDot
import com.naryzach.journal.ui.components.DatePickerSheet
import com.naryzach.journal.ui.components.Fmt
import com.naryzach.journal.ui.components.MoodIcon
import com.naryzach.journal.ui.components.MoodPicker
import com.naryzach.journal.ui.components.PhotoThumb
import com.naryzach.journal.ui.components.PersonChip
import com.naryzach.journal.ui.components.TagChip
import com.naryzach.journal.ui.components.TimePickerDialog
import com.naryzach.journal.ui.components.appViewModel
import com.naryzach.journal.ui.components.container
import com.naryzach.journal.ui.components.moodColor
import com.naryzach.journal.ui.theme.writing
import kotlinx.coroutines.delay
import java.time.Instant

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
@Composable
fun EditorScreen(
    entryId: String,
    journalHint: String?,
    dayHint: Long?,
    promptHint: String?,
    templateId: String?,
    shared: Boolean,
    onClose: () -> Unit,
) {
    val key = "editor-$entryId-${journalHint}-${dayHint}-${promptHint?.hashCode()}-$templateId-$shared"
    val vm = appViewModel(key = key) { EditorViewModel(it, entryId, journalHint, dayHint, promptHint, templateId, shared) }
    val c = container()
    val context = LocalContext.current
    val focus = LocalFocusManager.current
    val w = MaterialTheme.writing
    val journals by vm.journals.collectAsStateWithLifecycle()
    val tagCounts by vm.tagCounts.collectAsStateWithLifecycle()
    val peopleCounts by vm.peopleCounts.collectAsStateWithLifecycle()
    val templates by vm.templates.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    val bodyFocus = remember { FocusRequester() }

    var journalMenu by remember { mutableStateOf(false) }
    var overflow by remember { mutableStateOf(false) }
    var datePicker by remember { mutableStateOf(false) }
    var timePicker by remember { mutableStateOf(false) }
    var moodDialog by remember { mutableStateOf(false) }
    var tagDialog by remember { mutableStateOf(false) }
    var personDialog by remember { mutableStateOf(false) }
    var templateSheet by remember { mutableStateOf(false) }
    var promptDialog by remember { mutableStateOf(false) }
    var recordDialog by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var pendingCamera by remember { mutableStateOf<Pair<java.io.File, Uri>?>(null) }

    // ---- saving when the screen goes away ------------------------------------------------------------------
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle, vm) {
        val observer = LifecycleEventObserver { _, e -> if (e == Lifecycle.Event.ON_STOP) vm.flushAsync() }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer); vm.flushAsync() }
    }
    BackHandler { vm.close(onClose) }
    LaunchedEffect(vm.message) { vm.message?.let { snackbar.showSnackbar(it); vm.message = null } }
    LaunchedEffect(vm.loaded) {
        if (vm.loaded && vm.isNew) runCatching { bodyFocus.requestFocus() }
    }

    // ---- launchers -----------------------------------------------------------------------------------------
    val photoPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(10)) { uris -> if (uris.isNotEmpty()) vm.addPhotos(uris) }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { ok ->
        pendingCamera?.let { (file, _) -> if (ok) vm.addCameraPhoto(file) else file.delete() }
        pendingCamera = null
    }
    val micPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        if (ok) { if (vm.startRecording()) recordDialog = true } else vm.message = "Allow the microphone to record voice notes."
    }
    val locationPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        if (ok) vm.addLocation() else vm.message = "Allow location to add where you are."
    }

    fun pickPhotos() { c.lock.expectExternalScreen(); photoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
    fun takePhoto() {
        val target = c.media.newCameraTarget()
        pendingCamera = target
        c.lock.expectExternalScreen()
        try { camera.launch(target.second) } catch (e: Exception) { vm.message = "No camera app was found."; pendingCamera = null }
    }
    fun record() {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            if (vm.startRecording()) recordDialog = true
        } else micPermission.launch(Manifest.permission.RECORD_AUDIO)
    }
    fun locate() {
        if (c.places.hasPermission()) vm.addLocation() else locationPermission.launch(Manifest.permission.ACCESS_COARSE_LOCATION)
    }

    val ink = MaterialTheme.colorScheme.onSurface
    val bodyStyle = TextStyle(fontFamily = w.family, fontSize = (17 * w.scale).sp, lineHeight = (27 * w.scale).sp, color = ink)
    val titleStyle = TextStyle(fontFamily = w.family, fontSize = (26 * w.scale).sp, lineHeight = (34 * w.scale).sp, fontWeight = FontWeight.Bold, color = ink)
    val dim = MaterialTheme.colorScheme.outline
    val accent = MaterialTheme.colorScheme.primary
    val codeBg = MaterialTheme.colorScheme.surfaceContainerHigh
    val highlight = remember(dim, accent, codeBg) { MarkdownHighlight(dim, accent, codeBg) }
    val journal = journals.firstOrNull { it.id == vm.journalId }
    val zone = vm.zone()

    // ---- keeping the line being typed on screen -------------------------------------------------------------
    // The body grows inside a scrolling column, and the keyboard covers the bottom of it. Compose does not reliably scroll
    // that column to the cursor, so the text used to run on behind the keyboard. Follow the cursor explicitly.
    val bringIntoView = remember { BringIntoViewRequester() }
    var bodyLayout by remember { mutableStateOf<TextLayoutResult?>(null) }
    var bodyFocused by remember { mutableStateOf(false) }
    val lineHeightPx = with(LocalDensity.current) { bodyStyle.lineHeight.toPx() }
    val imeBottom = WindowInsets.ime.getBottom(LocalDensity.current)
    suspend fun revealCursor() {
        val layout = bodyLayout ?: return
        val at = vm.body.selection.end.coerceIn(0, layout.layoutInput.text.length)
        val r = layout.getCursorRect(at)
        // the cursor's line plus about a line of context under it, so the text never sits flush against the toolbar
        bringIntoView.bringIntoView(Rect(r.left, r.top - lineHeightPx * 0.5f, r.right, r.bottom + lineHeightPx * 1.5f))
    }
    // typing, Enter, a tap, undo: the cursor moved or the text re-laid out
    LaunchedEffect(vm.body.selection.end, bodyLayout, bodyFocused) { if (bodyFocused) revealCursor() }
    // the keyboard opened or closed: wait for its animation to settle, then bring the cursor back into the smaller or larger area
    LaunchedEffect(imeBottom) { if (bodyFocused) { delay(80); revealCursor() } }

    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    val note = vm.habitNote
                    Text(
                        note ?: when (vm.status) { SaveStatus.SAVED -> "Saved"; SaveStatus.DIRTY -> "Saving…"; SaveStatus.IDLE -> if (vm.isNew) "New entry" else "" },
                        style = MaterialTheme.typography.labelMedium,
                        color = if (note != null) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                        fontWeight = if (note != null) FontWeight.SemiBold else null,
                        maxLines = 1,
                    )
                },
                navigationIcon = { IconButton({ vm.close(onClose) }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Save and close") } },
                actions = {
                    if (vm.canUndo) IconButton(vm::undo) { Icon(Icons.AutoMirrored.Filled.Undo, "Undo") }
                    if (vm.canRedo) IconButton(vm::redo) { Icon(Icons.AutoMirrored.Filled.Redo, "Redo") }
                    IconButton(vm::toggleStar) {
                        Icon(if (vm.starred) Icons.Filled.Star else Icons.Filled.StarBorder, if (vm.starred) "Remove from favorites" else "Add to favorites",
                            tint = if (vm.starred) MaterialTheme.colorScheme.tertiary else MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    IconButton({ vm.close(onClose) }) { Icon(Icons.Filled.Check, "Done", tint = MaterialTheme.colorScheme.primary) }
                    IconButton({ overflow = true }) { Icon(Icons.Filled.MoreVert, "More") }
                    DropdownMenu(overflow, { overflow = false }) {
                        DropdownMenuItem(text = { Text("Delete entry") }, leadingIcon = { Icon(Icons.Filled.Delete, null, tint = MaterialTheme.colorScheme.error) }, onClick = { overflow = false; confirmDelete = true })
                    }
                },
            )
        },
        bottomBar = {
            Surface(Modifier.imePadding().navigationBarsPadding(), color = MaterialTheme.colorScheme.surfaceContainer, tonalElevation = 2.dp) {
                Column {
                    // Line 1: Media & metadata tools (Photos, Audio, Mood, People, Tags, Location, Template, Prompt)
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState())
                            .padding(horizontal = 4.dp, vertical = 2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        Tool(Icons.Filled.AddPhotoAlternate, "Add photos", ::pickPhotos)
                        Tool(Icons.Filled.PhotoCamera, "Take a photo", ::takePhoto)
                        Tool(Icons.Filled.Mic, "Record a voice note", ::record)
                        Tool(Icons.Filled.EmojiEmotions, "Mood", { moodDialog = true })
                        Tool(Icons.Outlined.Person, "People", { personDialog = true })
                        Tool(Icons.AutoMirrored.Filled.Label, "Tags", { tagDialog = true })
                        if (vm.locating) Box(Modifier.size(40.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp) }
                        else Tool(Icons.Filled.MyLocation, "Add location", ::locate)
                        Tool(Icons.AutoMirrored.Filled.NoteAdd, "Use a template", { templateSheet = true })
                        Tool(Icons.Filled.Lightbulb, "Writing prompt", { promptDialog = true })
                    }
                    HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.35f))
                    // Line 2: Text formatting tools
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState())
                            .padding(horizontal = 4.dp, vertical = 2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        Tool(Icons.Filled.FormatBold, "Bold", vm::bold)
                        Tool(Icons.Filled.FormatItalic, "Italic", vm::italic)
                        Tool(Icons.Filled.Title, "Heading", vm::heading)
                        Tool(Icons.AutoMirrored.Filled.FormatListBulleted, "Bulleted list", vm::bullets)
                        Tool(Icons.Filled.FormatListNumbered, "Numbered list", vm::numbered)
                        Tool(Icons.Filled.Checklist, "Checklist", vm::checklist)
                        Tool(Icons.Filled.FormatQuote, "Quote", vm::quote)
                        Tool(Icons.Filled.Link, "Link", vm::link)
                    }
                }
            }
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        if (!vm.loaded) return@Scaffold
        Column(Modifier.padding(padding).fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp)) {
            // journal, date, time
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box {
                    AssistChip(
                        onClick = { if (journals.size > 1) journalMenu = true },
                        label = { Text(journal?.name ?: "Journal") },
                        leadingIcon = { ColorDot(Color(journal?.color ?: 0xFF3F7D6B.toInt()), size = 10.dp) },
                    )
                    DropdownMenu(journalMenu, { journalMenu = false }) {
                        journals.forEach { j ->
                            DropdownMenuItem(
                                text = { Text(j.name) }, leadingIcon = { ColorDot(Color(j.color), size = 10.dp) },
                                onClick = { vm.setJournal(j.id); journalMenu = false },
                            )
                        }
                    }
                }
                AssistChip({ datePicker = true }, label = { Text(Fmt.date(vm.createdAt, zone)) })
                AssistChip({ timePicker = true }, label = { Text(Fmt.time(vm.createdAt, zone)) })
            }
            Spacer(Modifier.height(8.dp))

            // title
            BasicTextField(
                value = vm.title, onValueChange = vm::onTitleChange, textStyle = titleStyle, cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
                modifier = Modifier.fillMaxWidth(),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Next),
                keyboardActions = KeyboardActions(onNext = { bodyFocus.requestFocus() }),
                decorationBox = { inner ->
                    Box { if (vm.title.isEmpty()) Text("Title", style = titleStyle.copy(color = MaterialTheme.colorScheme.outline.copy(alpha = 0.7f))); inner() }
                },
            )
            Spacer(Modifier.height(6.dp))

            // body
            BasicTextField(
                value = vm.body, onValueChange = vm::onBodyChange, textStyle = bodyStyle, cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
                visualTransformation = highlight,
                onTextLayout = { bodyLayout = it },
                modifier = Modifier.fillMaxWidth().defaultMinSize(minHeight = 220.dp)
                    .bringIntoViewRequester(bringIntoView)
                    .onFocusChanged { bodyFocused = it.isFocused }
                    .focusRequester(bodyFocus),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                decorationBox = { inner ->
                    Box { if (vm.body.text.isEmpty()) Text("Write something…", style = bodyStyle.copy(color = MaterialTheme.colorScheme.outline.copy(alpha = 0.7f))); inner() }
                },
            )

            // details: mood, place, weather, tags
            Spacer(Modifier.height(16.dp))
            val photos = vm.attachments.filter { it.kind == AttachmentKind.PHOTO }
            val audio = vm.attachments.filter { it.kind == AttachmentKind.AUDIO }
            if (photos.isNotEmpty()) {
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    photos.forEach { p ->
                        Box {
                            PhotoThumb(c.media.file(p.fileName), Modifier.size(104.dp).clip(RoundedCornerShape(12.dp)), px = 300)
                            Box(
                                Modifier.align(Alignment.TopEnd).padding(4.dp).size(24.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.55f)).clickable { vm.removeAttachment(p.id) },
                                contentAlignment = Alignment.Center,
                            ) { Icon(Icons.Filled.Close, "Remove photo", Modifier.size(14.dp), tint = Color.White) }
                        }
                    }
                }
                Spacer(Modifier.height(10.dp))
            }
            audio.forEach { a ->
                AudioRow(a.id, c.media.file(a.fileName), a.durationMs, onRemove = { vm.removeAttachment(a.id) }, modifier = Modifier.padding(bottom = 8.dp))
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (vm.mood in 1..5) AssistChip(
                    { moodDialog = true }, label = { Text(MOOD_NAMES[vm.mood]) },
                    leadingIcon = { MoodIcon(vm.mood, size = 18.dp) },
                )
                if (vm.placeName.isNotBlank()) AssistChip(
                    { vm.clearPlace() }, label = { Text(vm.placeName) }, leadingIcon = { Icon(Icons.Filled.Place, null, Modifier.size(18.dp)) },
                    trailingIcon = { Icon(Icons.Filled.Close, "Remove location", Modifier.size(16.dp)) },
                )
                if (vm.weather.isNotBlank()) AssistChip({}, label = { Text(vm.weather) }, leadingIcon = { Icon(Icons.Filled.WbSunny, null, Modifier.size(18.dp)) })
                vm.people.forEach { p ->
                    PersonChip(p, onClick = { vm.removePerson(p) }, trailing = { Icon(Icons.Filled.Close, "Remove person", Modifier.padding(start = 2.dp).size(14.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant) })
                }
                PersonChip("+ person", onClick = { personDialog = true })
                vm.tags.forEach { t ->
                    TagChip(t, onClick = { vm.removeTag(t) }, trailing = { Icon(Icons.Filled.Close, "Remove tag", Modifier.padding(start = 2.dp).size(14.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant) })
                }
                TagChip("+ tag", onClick = { tagDialog = true })
            }
            Text(
                "${Fmt.count(vm.wordCount, "word")}", Modifier.padding(top = 14.dp, bottom = 32.dp),
                style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.outline,
            )
        }
    }

    // ---- dialogs -------------------------------------------------------------------------------------------
    if (datePicker) DatePickerSheet(vm.date.toEpochDay(), onPick = { vm.setDay(it); datePicker = false }, onDismiss = { datePicker = false })
    if (timePicker) {
        val t = Instant.ofEpochMilli(vm.createdAt).atZone(zone)
        TimePickerDialog(t.hour, t.minute, onPick = { h, m -> vm.setTime(h, m); timePicker = false }, onDismiss = { timePicker = false })
    }
    if (moodDialog) AlertDialog(
        onDismissRequest = { moodDialog = false }, title = { Text("How are you feeling?") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                MoodPicker(vm.mood, { vm.chooseMood(it); if (it != 0) moodDialog = false })
                if (vm.mood in 1..5) Text(MOOD_NAMES[vm.mood], color = moodColor(vm.mood), fontWeight = FontWeight.SemiBold)
            }
        },
        confirmButton = { TextButton({ moodDialog = false }) { Text("Done") } },
    )
    if (personDialog) PersonDialog(vm.people, peopleCounts.map { it.person }, onAdd = vm::addPeople, onRemove = vm::removePerson, onDismiss = { personDialog = false })
    if (tagDialog) TagDialog(vm.tags, tagCounts.map { it.tag }, onAdd = vm::addTags, onRemove = vm::removeTag, onDismiss = { tagDialog = false })
    if (templateSheet) TemplateSheet(templates, onPick = { vm.applyTemplate(it); templateSheet = false }, onDismiss = { templateSheet = false })
    if (promptDialog) PromptDialog(onUse = { vm.usePrompt(it); promptDialog = false }, onDismiss = { promptDialog = false })
    if (recordDialog) RecordDialog(
        ms = vm.recordingMs,
        onStop = { vm.stopRecording(); recordDialog = false },
        onCancel = { vm.cancelRecording(); recordDialog = false },
    )
    if (confirmDelete) AlertDialog(
        onDismissRequest = { confirmDelete = false }, title = { Text("Delete this entry?") },
        text = { Text("It moves to the trash, where it stays for 30 days.") },
        confirmButton = { TextButton({ confirmDelete = false; vm.discardOrTrash(onClose) }) { Text("Delete", color = MaterialTheme.colorScheme.error) } },
        dismissButton = { TextButton({ confirmDelete = false }) { Text("Cancel") } },
    )
}

@Composable
private fun Tool(icon: ImageVector, description: String, onClick: () -> Unit) {
    IconButton(onClick, modifier = Modifier.size(40.dp)) {
        Icon(icon, description, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(20.dp))
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TagDialog(current: List<String>, all: List<String>, onAdd: (String) -> Unit, onRemove: (String) -> Unit, onDismiss: () -> Unit) {
    var text by remember { mutableStateOf("") }
    val suggestions = remember(text, current, all) {
        val q = text.trim().removePrefix("#").lowercase()
        all.filter { it !in current && (q.isEmpty() || it.startsWith(q) || it.contains(q)) }.take(12)
    }
    fun submit() { if (text.isNotBlank()) { onAdd(text); text = "" } }
    AlertDialog(
        onDismissRequest = { submit(); onDismiss() },
        title = { Text("Tags") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(
                    text, { if (it.endsWith(",")) { onAdd(it); text = "" } else text = it },
                    label = { Text("Add a tag") }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done, capitalization = KeyboardCapitalization.None),
                    keyboardActions = KeyboardActions(onDone = { submit() }),
                    supportingText = { Text("Separate several with commas") },
                )
                if (current.isNotEmpty()) FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    current.forEach { t -> TagChip(t, selected = true, onClick = { onRemove(t) }) }
                }
                if (suggestions.isNotEmpty()) {
                    Text("Your other tags", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        suggestions.forEach { t -> TagChip(t, onClick = { onAdd(t) }) }
                    }
                }
            }
        },
        confirmButton = { TextButton({ submit(); onDismiss() }) { Text("Done") } },
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TemplateSheet(templates: List<EntryTemplate>, onPick: (EntryTemplate) -> Unit, onDismiss: () -> Unit) {
    ModalBottomSheet(onDismissRequest = onDismiss) {
        Column(Modifier.padding(bottom = 24.dp).verticalScroll(rememberScrollState())) {
            Text("Start from a template", style = MaterialTheme.typography.titleLarge, modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp))
            templates.forEach { t ->
                Column(Modifier.fillMaxWidth().clickable { onPick(t) }.padding(horizontal = 20.dp, vertical = 12.dp)) {
                    Text(t.name, fontWeight = FontWeight.SemiBold)
                    Text(
                        com.naryzach.journal.core.Md.preview(t.body, 90), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1,
                    )
                }
                HorizontalDivider(Modifier.padding(horizontal = 20.dp), color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.5f))
            }
        }
    }
}

@Composable
private fun PromptDialog(onUse: (String) -> Unit, onDismiss: () -> Unit) {
    var prompt by remember { mutableStateOf(Prompts.random()) }
    AlertDialog(
        onDismissRequest = onDismiss, title = { Text("Need an idea?") },
        text = { Text(prompt, style = MaterialTheme.typography.bodyLarge.copy(fontFamily = androidx.compose.ui.text.font.FontFamily.Serif)) },
        confirmButton = { TextButton({ onUse(prompt) }) { Text("Write about this") } },
        dismissButton = { TextButton({ prompt = Prompts.random(prompt) }) { Text("Another") } },
    )
}

@Composable
private fun RecordDialog(ms: Long, onStop: () -> Unit, onCancel: () -> Unit) {
    AlertDialog(
        onDismissRequest = onCancel,
        title = { Text("Recording…") },
        text = {
            Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Box(Modifier.size(64.dp).clip(CircleShape).background(MaterialTheme.colorScheme.errorContainer), contentAlignment = Alignment.Center) {
                    Icon(Icons.Filled.Mic, null, Modifier.size(32.dp), tint = MaterialTheme.colorScheme.error)
                }
                Text(Fmt.duration(ms.coerceAtLeast(0)), style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
            }
        },
        confirmButton = { TextButton(onStop) { Icon(Icons.Filled.Stop, null, Modifier.size(18.dp)); Text("Stop and keep", Modifier.padding(start = 6.dp)) } },
        dismissButton = { TextButton(onCancel) { Text("Discard") } },
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PersonDialog(current: List<String>, all: List<String>, onAdd: (String) -> Unit, onRemove: (String) -> Unit, onDismiss: () -> Unit) {
    var text by remember { mutableStateOf("") }
    val suggestions = remember(text, current, all) {
        val q = text.trim().lowercase()
        all.filter { it !in current && (q.isEmpty() || it.lowercase().contains(q)) }.take(12)
    }
    fun submit() { if (text.isNotBlank()) { onAdd(text); text = "" } }
    AlertDialog(
        onDismissRequest = { submit(); onDismiss() },
        title = { Text("People") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(
                    text, { if (it.endsWith(",")) { onAdd(it); text = "" } else text = it },
                    label = { Text("Add a person") }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done, capitalization = KeyboardCapitalization.Words),
                    keyboardActions = KeyboardActions(onDone = { submit() }),
                    supportingText = { Text("Separate several with commas") },
                )
                if (current.isNotEmpty()) FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    current.forEach { p -> PersonChip(p, selected = true, onClick = { onRemove(p) }) }
                }
                if (suggestions.isNotEmpty()) {
                    Text("People you've mentioned", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        suggestions.forEach { p -> PersonChip(p, onClick = { onAdd(p) }) }
                    }
                }
            }
        },
        confirmButton = { TextButton({ submit(); onDismiss() }) { Text("Done") } },
    )
}
