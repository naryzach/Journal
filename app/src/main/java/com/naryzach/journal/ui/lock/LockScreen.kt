package com.naryzach.journal.ui.lock

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Backspace
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Fingerprint
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.journal.data.settings.AppSettings
import com.naryzach.journal.data.settings.LockMode
import com.naryzach.journal.lock.LockManager
import com.naryzach.journal.lock.PinResult
import com.naryzach.journal.ui.components.container
import kotlinx.coroutines.delay

/** Covers the whole app until the person proves it's them. */
@Composable
fun LockScreen(activity: FragmentActivity) {
    val c = container()
    val context = LocalContext.current
    val settings by c.settings.settings.collectAsStateWithLifecycle(initialValue = AppSettings())
    var entered by remember { mutableStateOf("") }
    var message by remember { mutableStateOf<String?>(null) }
    var wait by remember { mutableIntStateOf(c.lock.throttleSecondsLeft()) }
    val pinMode = settings.lockMode == LockMode.PIN
    val bio = pinMode && settings.lockBiometric && LockManager.biometricAvailable(context)

    // while locked, Back leaves the app instead of walking through the screens hidden underneath, and any open keyboard goes away
    androidx.activity.compose.BackHandler { activity.moveTaskToBack(true) }
    val focus = androidx.compose.ui.platform.LocalFocusManager.current
    LaunchedEffect(Unit) { focus.clearFocus(force = true) }

    fun askSystem() {
        LockManager.prompt(
            activity, "Unlock Journal", allowDeviceCredential = settings.lockMode == LockMode.DEVICE,
            onSuccess = { c.lock.unlock() }, onFailure = { message = it.takeIf { m -> m.isNotBlank() } },
        )
    }
    LaunchedEffect(settings.lockMode, bio) {
        if (settings.lockMode == LockMode.DEVICE || bio) { delay(250); askSystem() }
    }
    LaunchedEffect(wait) { if (wait > 0) { delay(1000); wait = c.lock.throttleSecondsLeft() } }

    fun submit() {
        if (entered.isEmpty() || wait > 0) return
        when (val r = c.lock.tryPin(entered)) {
            PinResult.Ok -> {}
            is PinResult.Wrong -> { message = "Wrong PIN. ${r.attemptsLeft} ${if (r.attemptsLeft == 1) "try" else "tries"} left."; entered = "" }
            is PinResult.Throttled -> { wait = r.seconds; message = null; entered = "" }
        }
    }

    Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
        Column(Modifier.systemBarsPadding().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
            Box(Modifier.size(64.dp).clip(CircleShape).background(MaterialTheme.colorScheme.primaryContainer), contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.Lock, null, Modifier.size(30.dp), tint = MaterialTheme.colorScheme.onPrimaryContainer)
            }
            Spacer(Modifier.height(16.dp))
            Text("Journal is locked", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
            if (pinMode) {
                Spacer(Modifier.height(20.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(14.dp), modifier = Modifier.height(20.dp)) {
                    repeat(entered.length.coerceAtLeast(4)) { i ->
                        Box(Modifier.size(14.dp).clip(CircleShape).background(if (i < entered.length) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant))
                    }
                }
                Text(
                    when {
                        wait > 0 -> "Too many wrong tries. Wait ${wait}s."
                        else -> message ?: " "
                    },
                    Modifier.padding(top = 12.dp).height(22.dp), style = MaterialTheme.typography.bodyMedium,
                    color = if (wait > 0 || message != null) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center,
                )
                Spacer(Modifier.height(12.dp))
                Keypad(
                    onDigit = { if (entered.length < 8) { entered += it; message = null } },
                    onBackspace = { entered = entered.dropLast(1) },
                    onOk = ::submit,
                    onBio = if (bio) ({ askSystem() }) else null,
                )
            } else {
                Text(message ?: "Use your phone's lock to open it.", Modifier.padding(top = 8.dp, bottom = 24.dp), color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
                Button({ askSystem() }) { Icon(Icons.Filled.Fingerprint, null); Text("Unlock", Modifier.padding(start = 8.dp)) }
            }
        }
    }
}

@Composable
private fun Keypad(onDigit: (String) -> Unit, onBackspace: () -> Unit, onOk: () -> Unit, onBio: (() -> Unit)?) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        for (row in listOf("123", "456", "789")) Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            row.forEach { d -> Key(onClick = { onDigit(d.toString()) }) { Text("$d", fontSize = 26.sp, fontWeight = FontWeight.Medium) } }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            if (onBio != null) Key(onClick = onBio, flat = true) { Icon(Icons.Filled.Fingerprint, "Use fingerprint or face", Modifier.size(28.dp), tint = MaterialTheme.colorScheme.primary) }
            else Key(onClick = onBackspace, flat = true) { Icon(Icons.AutoMirrored.Filled.Backspace, "Delete", Modifier.size(24.dp)) }
            Key(onClick = { onDigit("0") }) { Text("0", fontSize = 26.sp, fontWeight = FontWeight.Medium) }
            Key(onClick = onOk, flat = true) { Icon(Icons.Filled.Check, "Unlock", Modifier.size(28.dp), tint = MaterialTheme.colorScheme.primary) }
        }
        if (onBio != null) TextButton(onBackspace) { Icon(Icons.AutoMirrored.Filled.Backspace, null, Modifier.size(18.dp)); Text("Delete", Modifier.padding(start = 6.dp)) }
    }
}

@Composable
private fun Key(onClick: () -> Unit, flat: Boolean = false, content: @Composable () -> Unit) {
    Box(
        Modifier.size(72.dp).clip(CircleShape).background(if (flat) androidx.compose.ui.graphics.Color.Transparent else MaterialTheme.colorScheme.surfaceContainer).clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) { content() }
}
