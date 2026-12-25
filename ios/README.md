# Journal (iOS)

Native Swift / SwiftUI journaling app for iOS (16.0+) at full feature and visual-feel parity with Journal for Android (v1.1.4):

- **Paper-and-Forest Editorial Theme (`JournalTheme`)**: Warm cream paper light mode (`#FAF7F2` / `#2F5D50`), forest-slate dark mode (`#111513` / `#8CCBB5`), System/Light/Dark switching, serif writing typography (toggleable to Sans) with 4 text sizes (`0.9x`–`1.3x`), semantic vector mood face icons, and harmonized Capsule `TagChip` & `PersonChip` pills.
- **Timeline & Dedicated Entry Reader**: Sticky month headers, `EntryCard` with `DateBadge` and photo thumbnails, On This Day, daily Writing Prompts, Backup Nudge, full Filter Sheet (moods, favorites, photos, date range, multi-tag AND), multi-select Move/Trash with Undo toast, rendered Markdown with interactive checkable `- [ ]` task lists, pinch-zoom photo viewer, audio playback, Share text/PDF, and 30-day Trash.
- **Two-Row Cursor-Aware Markdown Editor**: Row 1 (photo picker, camera, voice notes, mood, people, tags, location + Open-Meteo weather, templates with `{date}`/`{weekday}`/`{time}`/`{year}`, prompts) and Row 2 (selection/cursor-aware Bold, Italic, Cycle Heading, Bulleted/Numbered/Checklist, Quote, Link), smart list continuation on Enter, cursor kept in view above keyboard/toolbar, Undo/Redo, back-dating Date/Time chips, autosave, and quiet habit-completion banner.
- **Calendar**: Custom swipeable month grid with writing-heat shading (levels 0–4), mood dot, `#10B981` habit completion dot, configurable week start, inline Day Habits card (Yes/No & numeric steppers), and Write for Selected Day.
- **Habits + Journal-Linked Auto-Completion**: 7-day `WeekCalendarBar`, Yes/No & numeric targets, `"Fill in from my journaling"` toggle (auto check-off or daily word count without regressing past days), 24 emoji icons, 9 colors, flexible schedules, per-habit daily reminders, and full `HabitDetailSheet` (2×2 stats, numeric averages, weekly pattern chart, interactive month calendar).
- **Insights**: Time range selector (`30d`/`90d`/`1y`/`All`), horizontally scrollable full-history Writing Days Heatmap, smoothed Mood Trend chart & distribution, weekday/time-of-day writing patterns, journals breakdown, and tappable Top Tags & Top People.
- **Encrypted Backup & Privacy**: Android-compatible `.zip` archives with optional AES-256-GCM + PBKDF2-HMAC-SHA256 (`JRNLENC1`) passphrase encryption, WebDAV NAS backup with Keychain credentials and self-signed TLS SHA-256 certificate pinning (never a trust-all manager), background task completion (`beginBackgroundTask`) with completion notifications, local/iCloud folder backup, PDF/Markdown/Plain-text export, and Face ID / Touch ID / Journal PIN lock + privacy blur.

## Building & Testing

```bash
# Run JournalKit unit tests
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift test

# Build iOS Release app
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun xcodebuild \
  -project Journal.xcodeproj -scheme Journal -configuration Release \
  -destination "generic/platform=iOS" -derivedDataPath build/DerivedData \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
```
