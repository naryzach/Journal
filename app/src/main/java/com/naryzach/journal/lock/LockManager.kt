package com.naryzach.journal.lock

import android.content.Context
import android.os.SystemClock
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import com.naryzach.journal.core.PinHasher
import com.naryzach.journal.data.settings.LockMode
import com.naryzach.journal.data.settings.SecretStore
import com.naryzach.journal.data.settings.SettingsRepository
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

enum class LockState { UNKNOWN, LOCKED, UNLOCKED }

sealed interface PinResult {
    data object Ok : PinResult
    data class Wrong(val attemptsLeft: Int) : PinResult
    data class Throttled(val seconds: Int) : PinResult
}

/**
 * Decides when the journal is hidden behind the lock screen. The app starts locked; it locks again when it has been out of
 * sight for longer than the chosen timeout. Content is never composed while locked, so it can't show in the app switcher either.
 */
class LockManager(
    context: Context,
    private val settings: SettingsRepository,
    private val secrets: SecretStore,
) {
    private val prefs = context.getSharedPreferences("lock_state", Context.MODE_PRIVATE)
    private val _state = MutableStateFlow(LockState.UNKNOWN)
    val state: StateFlow<LockState> = _state.asStateFlow()

    private var leftAt = 0L
    private var skipNext = false

    /** Call right before opening another app's screen (camera, file picker): coming back from it must not count as leaving. */
    fun expectExternalScreen() { skipNext = true }

    suspend fun onCreate() {
        _state.value = if (isLockActive()) LockState.LOCKED else LockState.UNLOCKED
    }

    fun onStop() { leftAt = SystemClock.elapsedRealtime() }

    suspend fun onStart() {
        if (_state.value == LockState.UNKNOWN) return
        if (skipNext) { skipNext = false; return }
        if (_state.value == LockState.LOCKED) return
        if (!isLockActive()) { _state.value = LockState.UNLOCKED; return }
        val timeoutMs = settings.current().lockTimeout.seconds * 1000L
        if (leftAt > 0 && SystemClock.elapsedRealtime() - leftAt >= timeoutMs) _state.value = LockState.LOCKED
    }

    /** Lock now, from the app's own "Lock" button. */
    suspend fun lockNow() { if (isLockActive()) _state.value = LockState.LOCKED }

    fun unlock() {
        prefs.edit().putInt("fails", 0).putLong("until", 0).apply()
        _state.value = LockState.UNLOCKED
    }

    /** A PIN lock whose PIN is gone (the app data was restored on another phone) can't ever be opened, so it counts as off. */
    suspend fun isLockActive(): Boolean {
        val s = settings.current()
        return when (s.lockMode) {
            LockMode.OFF -> false
            LockMode.DEVICE -> true
            LockMode.PIN -> secrets.has(SecretStore.PIN_HASH)
        }
    }

    // ---- PIN -----------------------------------------------------------------------------------------

    fun hasPin() = secrets.has(SecretStore.PIN_HASH)

    fun setPin(pin: String) { secrets.put(SecretStore.PIN_HASH, PinHasher.hash(pin)); resetAttempts() }

    fun clearPin() { secrets.remove(SecretStore.PIN_HASH); resetAttempts() }

    fun checkPin(pin: String): Boolean = secrets.get(SecretStore.PIN_HASH)?.let { PinHasher.verify(pin, it) } == true

    private fun resetAttempts() { prefs.edit().putInt("fails", 0).putLong("until", 0).apply() }

    /** Tries [pin]. After five wrong tries in a row the keypad waits 30 seconds, doubling each further round. The count survives a restart. */
    fun tryPin(pin: String): PinResult {
        val now = System.currentTimeMillis()
        val until = prefs.getLong("until", 0)
        if (now < until) return PinResult.Throttled(((until - now) / 1000).toInt() + 1)
        if (checkPin(pin)) { unlock(); return PinResult.Ok }
        val fails = prefs.getInt("fails", 0) + 1
        prefs.edit().putInt("fails", fails).apply()
        if (fails % MAX_TRIES == 0) {
            val round = fails / MAX_TRIES
            val wait = 30_000L shl (round - 1).coerceAtMost(8)
            prefs.edit().putLong("until", now + wait).apply()
            return PinResult.Throttled((wait / 1000).toInt())
        }
        return PinResult.Wrong(MAX_TRIES - fails % MAX_TRIES)
    }

    fun throttleSecondsLeft(): Int = ((prefs.getLong("until", 0) - System.currentTimeMillis()) / 1000).toInt().coerceAtLeast(0)

    // ---- biometrics ----------------------------------------------------------------------------------

    companion object {
        const val MAX_TRIES = 5
        private const val AUTH = BiometricManager.Authenticators.BIOMETRIC_WEAK or BiometricManager.Authenticators.DEVICE_CREDENTIAL

        /** Can the phone ask for a fingerprint / face / screen lock? */
        fun deviceAuthAvailable(context: Context): Boolean =
            BiometricManager.from(context).canAuthenticate(AUTH) == BiometricManager.BIOMETRIC_SUCCESS

        fun biometricAvailable(context: Context): Boolean =
            BiometricManager.from(context).canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK) == BiometricManager.BIOMETRIC_SUCCESS

        /** Shows the system prompt. [allowDeviceCredential] lets the phone's PIN/pattern stand in (the "phone lock" mode). */
        fun prompt(activity: FragmentActivity, title: String, allowDeviceCredential: Boolean, onSuccess: () -> Unit, onFailure: (String) -> Unit = {}) {
            val executor = ContextCompat.getMainExecutor(activity)
            val bp = BiometricPrompt(activity, executor, object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) = onSuccess()
                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) = onFailure(errString.toString())
            })
            val info = BiometricPrompt.PromptInfo.Builder().setTitle(title).apply {
                if (allowDeviceCredential) setAllowedAuthenticators(AUTH)
                else { setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_WEAK); setNegativeButtonText("Use PIN") }
            }.build()
            bp.authenticate(info)
        }
    }
}
