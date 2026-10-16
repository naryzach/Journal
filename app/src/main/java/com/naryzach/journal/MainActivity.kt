package com.naryzach.journal

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.lifecycleScope
import com.naryzach.journal.data.media.ImportedMedia
import com.naryzach.journal.data.settings.AppSettings
import com.naryzach.journal.lock.LockState
import com.naryzach.journal.ui.AppNav
import com.naryzach.journal.ui.components.SafeUriHandler
import com.naryzach.journal.ui.lock.LockScreen
import com.naryzach.journal.ui.theme.JournalTheme
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

/** FragmentActivity (not just ComponentActivity) because the system biometric prompt needs one. */
class MainActivity : FragmentActivity() {
    private val container get() = (application as JournalApp).container

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val c = container
        lifecycleScope.launch { c.lock.onCreate() }
        lifecycleScope.launch {
            c.settings.settings.map { it.secureScreen }.distinctUntilChanged().collect { secure ->
                if (secure) window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
                else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
        if (savedInstanceState == null) handle(intent)
        setContent {
            val settings by c.settings.settings.collectAsStateWithLifecycle(initialValue = AppSettings())
            val lock by c.lock.state.collectAsStateWithLifecycle()
            JournalTheme(settings) {
                CompositionLocalProvider(LocalUriHandler provides SafeUriHandler(this)) {
                    Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
                        if (lock != LockState.UNKNOWN) AppNav()
                        if (lock == LockState.LOCKED) LockScreen(this@MainActivity)
                    }
                }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        lifecycleScope.launch { container.lock.onStart() }
    }

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) container.lock.onStop()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handle(intent)
    }

    private fun handle(intent: Intent?) {
        intent ?: return
        when (intent.action) {
            ACTION_NEW_ENTRY -> container.incoming.value = Incoming.NewEntry
            ACTION_OPEN_HABITS -> container.incoming.value = Incoming.OpenHabit(intent.getStringExtra(EXTRA_HABIT_ID))
            Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE -> receiveShare(intent)
        }
    }

    /** Pulls text and pictures out of a share. The pictures are copied right away because the permission to read them ends with this call. */
    private fun receiveShare(intent: Intent) {
        val text = intent.getStringExtra(Intent.EXTRA_TEXT).orEmpty()
        val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT).orEmpty()
        val uris: List<Uri> = when {
            intent.action == Intent.ACTION_SEND_MULTIPLE ->
                (if (Build.VERSION.SDK_INT >= 33) intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java) else @Suppress("DEPRECATION") intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)).orEmpty()
            else ->
                listOfNotNull(if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java) else @Suppress("DEPRECATION") intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
        }
        lifecycleScope.launch {
            val photos = ArrayList<ImportedMedia>()
            for (u in uris) container.media.importPhoto(u)?.let { photos.add(it) }
            if (text.isNotBlank() || subject.isNotBlank() || photos.isNotEmpty()) {
                container.incoming.value = Incoming.Share(SharedContent(text, subject, photos))
            }
        }
    }

    companion object {
        const val ACTION_NEW_ENTRY = "com.naryzach.journal.NEW_ENTRY"
        const val ACTION_OPEN_HABITS = "com.naryzach.journal.OPEN_HABITS"
        const val EXTRA_HABIT_ID = "habit_id"
    }
}
