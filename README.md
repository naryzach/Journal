# Journal

A private journaling app for **Android** (Kotlin, Jetpack Compose, Room) and **iOS** (Swift, SwiftUI, in [`ios/`](ios/)). Entries live on the device; you choose whether copies also go to a **NAS**, to a **cloud drive**, or both, optionally encrypted with your own passphrase.

<p>
  <img src="docs/play-store/screenshots/01-timeline.png" alt="Timeline" width="200">
  <img src="docs/play-store/screenshots/05-editor.png" alt="Editor" width="200">
  <img src="docs/play-store/screenshots/05-entry-detail.png" alt="Entry detail" width="200">
  <img src="docs/play-store/screenshots/02-calendar.png" alt="Calendar" width="200">
  <img src="docs/play-store/screenshots/03-habits.png" alt="Habits" width="200">
  <img src="docs/play-store/screenshots/04-insights.png" alt="Insights" width="200">
</p>

## What it does

- **Writing**: Markdown with a formatting bar (bold, italic, headings, bullet / numbered / check lists, quotes, links), live
  highlighting while you type, auto-continued lists, undo / redo, autosave every second, tags, mood, a title, a back-dateable
  date and time, templates (daily reflection, gratitude, weekly review, dream log ... or your own), and writing prompts.
- **Media**: photos from the picker or camera (shrunk to ~0.4 MB, rotated upright), voice notes, optional location with an
  optional weather lookup (Open-Meteo, off by default). Photo viewer with pinch-zoom.
- **Finding things**: timeline grouped by month, search (every word must match, "quoted phrases" stay together), filters by
  tag, mood, favorites, photos and date range, several journals with colors, "On this day", calendar with a heat shade per
  day, trash with 30-day recovery.
- **Habits**: daily or specific-day habits with a streak counter and an optional reminder time; Loop Habits exports can be imported.
- **Insights**: current and longest streak, a 22-week writing heat map, mood over time, when you write, top tags.
- **Privacy**: app lock (phone biometrics / screen lock, or a separate PIN with throttling), "hide in the app switcher",
  Android's own cloud backup switched off for the app, reminder notifications that never show journal content.
- **Import / export**: full backup file (zip, optionally encrypted), PDF book, Markdown files (front matter + attachments),
  plain text; import from backup files, **Day One** exports (json / zip, with photos, audio, tags, places, weather), zips or
  folders of Markdown / text notes. Re-importing the same thing never duplicates entries.
- **Share to Journal** from other apps, a "New entry" launcher shortcut, a daily reminder.

## Backup

Two independent destinations, either or both:

| Destination | How | Good for |
|---|---|---|
| **NAS (WebDAV)** | username + password, folder on the server, optional pinned self-signed certificate | Synology, QNAP, TrueNAS, Unraid, OpenMediaVault, Nextcloud, ownCloud |
| **Cloud or folder** | any folder chosen with Android's file picker | Google Drive, OneDrive, Dropbox, Nextcloud app, the phone, SMB shares mounted by a file manager |

Options: automatic (soon after writing = 5 minutes after the first change, daily, weekly), Wi-Fi only, keep the newest N,
include photos and voice notes, **encrypt with a passphrase** (AES-256-GCM, PBKDF2-SHA256, 64 KiB authenticated chunks).
Every backup is read back and checked before it is uploaded, and the size is checked at the destination afterward. A
scheduled run is skipped when nothing changed since that destination's last good copy. Restore merges (newer entry wins)
or replaces, in one database transaction.

A backup you start by hand goes on, with a notification, when you leave the app or the screen goes off: it runs as a job of its
own, because Android closes an app's connections a few seconds after that. On a NAS a backup is called `.<name>.part` until all
of it has arrived, so one that broke off never shows up as a backup; the next good backup clears it away.

Backup file layout (a zip): `manifest.json`, `journals.json`, `templates.json`, `settings.json`, `media/<file>`,
`entries.jsonl` (one entry per line, so a big journal never sits in memory). Encrypted copies are `*.zip.enc`.

## Build and test

```
gradlew.bat :app:testDebugUnitTest :app:assembleRelease :app:assembleDebug
```

Use JDK 21 (set `JAVA_HOME` if it is not the default). On Linux or macOS run `sh ./gradlew` instead of `gradlew.bat`.

130 unit tests (Markdown, editing operations, crypto, PIN hashing, insights, reminders, search SQL, import / export formats,
Day One, WebDAV against a mock server). The release APK is signed with the debug key; `Journal.apk` / `Journal-debug.apk`
(git-ignored) are copies in the project root. Debug builds install next to the release build as "Journal (debug)".

`tools/webdav_server.py` is a tiny WebDAV server for testing the NAS path (the emulator reaches the PC at `10.0.2.2`);
`tools/make_seed.py` and `tools/make_dayone.py` generate a hundred-odd notes with photos and a Day One style export.

## Tested on an emulator (Android 15)

Writing and Markdown editing, tags, mood, autosave, the timeline, calendar, insights, filters, photo import and viewer,
voice recording and playback, NAS backup (plain and encrypted) with restore (merge and replace), cloud-folder backup,
backing up to both at once, the automatic "soon after writing" backup, passphrase prompts (wrong then right), PIN lock
(wrong PIN, cold start, away timeout), Share to Journal, Day One import with photo and audio, PDF export, Markdown import,
dark mode, the reminder alarm being scheduled.

## Not verified

- A real phone: camera capture, location + geocoding + weather (no network location on the emulator), biometric / phone-lock
  prompts (the emulator has no screen lock), the reminder notification actually appearing at 20:00, real Google Drive.
- A real NAS with HTTPS and a self-signed certificate (the pinning code is ported from SkiLog; only plain HTTP was run here).
- The Markdown and plain-text exports were written but not opened in another app; very large journals (thousands of photos).
- The PDF is laid out in memory, one page at a time (114 entries with photos gave 51 pages and 0.5 MB): fine for hundreds of
  entries, untested for tens of thousands.

## Limits worth knowing

- The on-device database is not encrypted (the app's private storage is protected by Android). The lock keeps people out of
  the app; encrypted backups protect the copies. A forgotten PIN or backup passphrase cannot be recovered.
- Search matches ASCII letters case-insensitively; accented capitals only match exactly.
- Android's own backup is off, so a new phone starts empty until you restore from one of your backups.
