package com.naryzach.journal.ui.more

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.journal.data.settings.AppSettings
import com.naryzach.journal.data.settings.LockMode
import com.naryzach.journal.data.settings.LockTimeout
import com.naryzach.journal.lock.LockManager
import com.naryzach.journal.ui.components.OptionRow
import com.naryzach.journal.ui.components.SectionTitle
import com.naryzach.journal.ui.components.SettingRow
import com.naryzach.journal.ui.components.SwitchRow
import com.naryzach.journal.ui.components.container
import kotlinx.coroutines.launch

private sealed interface PinDialog {
    /** Choose a new PIN; [then] runs once it's saved. */
    data class SetNew(val then: () -> Unit) : PinDialog
    /** Prove the current PIN before [then]. */
    data class Verify(val then: () -> Unit) : PinDialog
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SecurityScreen(onBack: () -> Unit) {
    val c = container()
    val context = LocalContext.current
    val activity = context as? FragmentActivity
    val scope = rememberCoroutineScope()
    val s by c.settings.settings.collectAsStateWithLifecycle(initialValue = AppSettings())
    var pinDialog by remember { mutableStateOf<PinDialog?>(null) }
    var timeoutMenu by remember { mutableStateOf(false) }
    var notice by remember { mutableStateOf<String?>(null) }
    val deviceOk = remember { LockManager.deviceAuthAvailable(context) }
    val bioOk = remember { LockManager.biometricAvailable(context) }

    fun setMode(mode: LockMode) { scope.launch { c.settings.update { it.copy(lockMode = mode) } } }

    /** Anything that weakens the lock first asks for the current credential. */
    fun confirmCurrent(then: () -> Unit) {
        when (s.lockMode) {
            LockMode.OFF -> then()
            LockMode.PIN -> pinDialog = PinDialog.Verify(then)
            LockMode.DEVICE -> activity?.let { LockManager.prompt(it, "Confirm it's you", true, onSuccess = then) } ?: then()
        }
    }

    Scaffold(topBar = { TopAppBar(title = { Text("App lock") }, navigationIcon = { IconButton(onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") } }) }) { padding ->
        Column(Modifier.padding(padding).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp)) {
            Text(
                "Keeps other people out of the app when they pick up your phone. Entries are stored in the app's private space, which Android encrypts along with the rest of the phone; backups can be encrypted separately with a passphrase.",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            notice?.let { Text(it, Modifier.padding(top = 8.dp), color = MaterialTheme.colorScheme.error) }

            SectionTitle("Lock with")
            OptionRow(s.lockMode == LockMode.OFF, "Nothing") { if (s.lockMode != LockMode.OFF) confirmCurrent { setMode(LockMode.OFF); notice = null } }
            OptionRow(
                s.lockMode == LockMode.DEVICE, "Phone lock", if (deviceOk) "Fingerprint, face, or your phone's PIN / pattern" else "Set up a screen lock in Android settings first",
            ) {
                if (!deviceOk) { notice = "This phone has no screen lock or fingerprint set up."; return@OptionRow }
                if (s.lockMode != LockMode.DEVICE) confirmCurrent {
                    // check that it works before relying on it
                    activity?.let { LockManager.prompt(it, "Turn on the phone lock", true, onSuccess = { setMode(LockMode.DEVICE); notice = null }, onFailure = { m -> notice = m }) }
                }
            }
            OptionRow(s.lockMode == LockMode.PIN, "Journal PIN", "A separate 4 to 8 digit PIN just for this app") {
                if (s.lockMode != LockMode.PIN) confirmCurrent { pinDialog = PinDialog.SetNew { setMode(LockMode.PIN); notice = null } }
            }

            if (s.lockMode == LockMode.PIN) {
                SettingRow("Change PIN", onClick = { pinDialog = PinDialog.Verify { pinDialog = PinDialog.SetNew {} } })
                if (bioOk) SwitchRow("Also allow fingerprint or face", s.lockBiometric) { v -> scope.launch { c.settings.update { it.copy(lockBiometric = v) } } }
            }
            if (s.lockMode != LockMode.OFF) {
                SectionTitle("Lock again")
                SettingRow(
                    "When I've been away", s.lockTimeout.label, onClick = { timeoutMenu = true },
                    trailing = {
                        DropdownMenu(timeoutMenu, { timeoutMenu = false }) {
                            LockTimeout.entries.forEach { t -> DropdownMenuItem(text = { Text(t.label) }, onClick = { timeoutMenu = false; scope.launch { c.settings.update { it.copy(lockTimeout = t) } } }) }
                        }
                    },
                )
                SettingRow("Lock now", "Close the journal behind the lock", onClick = { scope.launch { c.lock.lockNow() } })
            }
            SectionTitle("Screen")
            SwitchRow("Hide in the app switcher", s.secureScreen, "Also blocks screenshots and screen recording of the app") { v -> scope.launch { c.settings.update { it.copy(secureScreen = v) } } }
        }
    }

    pinDialog?.let { d ->
        when (d) {
            is PinDialog.SetNew -> NewPinDialog(
                onSet = { pin -> c.lock.setPin(pin); val then = d.then; pinDialog = null; then() },
                onDismiss = { pinDialog = null },
            )
            is PinDialog.Verify -> VerifyPinDialog(
                check = c.lock::checkPin,
                onOk = { val then = d.then; pinDialog = null; then() },
                onDismiss = { pinDialog = null },
            )
        }
    }
}

@Composable
private fun PinField(value: String, label: String, onChange: (String) -> Unit) {
    OutlinedTextField(
        value, { if (it.length <= 8 && it.all(Char::isDigit)) onChange(it) }, label = { Text(label) }, singleLine = true,
        visualTransformation = PasswordVisualTransformation(), keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword), modifier = Modifier.fillMaxWidth(),
    )
}

@Composable
private fun NewPinDialog(onSet: (String) -> Unit, onDismiss: () -> Unit) {
    var a by remember { mutableStateOf("") }
    var b by remember { mutableStateOf("") }
    val problem = when {
        a.length in 1..3 -> "Use at least 4 digits."
        b.isNotEmpty() && a != b -> "The two PINs don't match."
        else -> null
    }
    AlertDialog(
        onDismissRequest = onDismiss, title = { Text("Choose a PIN") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                PinField(a, "New PIN (4 to 8 digits)") { a = it }
                PinField(b, "Type it again") { b = it }
                problem?.let { Text(it, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall) }
                Text("If you forget it there is no way to recover it. You'd have to reinstall the app and restore from a backup.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        },
        confirmButton = { TextButton({ onSet(a) }, enabled = a.length >= 4 && a == b) { Text("Set PIN") } },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } },
    )
}

@Composable
private fun VerifyPinDialog(check: (String) -> Boolean, onOk: () -> Unit, onDismiss: () -> Unit) {
    var pin by remember { mutableStateOf("") }
    var wrong by remember { mutableStateOf(false) }
    AlertDialog(
        onDismissRequest = onDismiss, title = { Text("Enter your PIN") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                PinField(pin, "PIN") { pin = it; wrong = false }
                if (wrong) Text("That's not your PIN.", color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
            }
        },
        confirmButton = { TextButton({ if (check(pin)) onOk() else { wrong = true; pin = "" } }, enabled = pin.length >= 4) { Text("OK") } },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } },
    )
}
