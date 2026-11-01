# Journal (iOS)

Native Swift / SwiftUI journaling app for iOS, replicated faithfully from Journal for Android:
- **Timeline**: Chronological entries with mood emojis, preview snippets, tags, and people mentions.
- **Rich Markdown Editor**: Fast writing interface with headings, bold, italic, lists, quote blocks, mood selector, and word counter.
- **Calendar**: Graphical month view highlighting writing activity and days with entries.
- **Habits Tracker**: Track daily habits with completion checkboxes and streak counts.
- **Insights & Analytics**: Visual mood distribution chart (Swift Charts), writing streaks, word counts, and top tags.
- **Notebooks & Templates**: Organize entries by notebook (Personal, Work, Ideas & Dreams) with preloaded reflection templates.

## Building & Testing

```bash
# Run unit tests
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift test

# Build iOS release app
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun xcodebuild -project Journal.xcodeproj -scheme Journal -destination "generic/platform=iOS" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO -configuration Release build
```
