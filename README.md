# 🪺 Nook

A cozy, private journal for the people in your life.

Nook is an iPhone app for staying close to friends and family. You write down the moments you share and the small things worth remembering, and Nook gives you a gentle nudge when it's time to reach out. It doesn't read your contacts, keep scores, or count streaks.

<p>
  <img src="docs/screenshots/home.png" width="240" alt="Home: people grouped by how often you're in touch">
  <img src="docs/screenshots/profile.png" width="240" alt="A profile with birthday, partner, how you met, and a timeline of moments">
  <img src="docs/screenshots/new-moment.png" width="240" alt="Writing a new moment with a follow-up">
</p>

## 🌿 What it does

- **Circles.** People are grouped by how often you're in touch: Everyday, Often, Sometimes, Rarely. You can rename, recolor, and re-time each one.
- **Moments.** Log a coffee or a long call in three taps and build a quiet timeline with each person.
- **The little things.** Birthdays, partners, how you met, and up to three fields you name yourself.
- **Follow-ups.** Attach "Ask how the interview went" to a moment and Nook reminds you on the day.
- **Gentle nudges.** At most one check-in nudge a day, never on a rigid schedule. Mute them for one person, a circle, or everyone.
- **Quick capture.** Home Screen and Lock Screen widgets, plus shortcuts on the app icon.

## 🔒 Privacy

Your journal is stored on your device. Nook has no account, server, analytics, ads, or third-party code, and it makes no network requests. Reminders are local notifications.

You can export the whole journal as a CSV file and import it again. Where that file goes is up to you.

## 🛠️ Building

Nook runs on iOS 17 and later, iPhone only. It has no dependencies.

1. Open `nook.xcodeproj` in Xcode 26 or later. It's currently built with Xcode 27.3.
2. Choose the `nook` scheme and an iPhone simulator, then run.

To run it on your own iPhone, set your team and a unique bundle identifier for both the `nook` and `NookWidgetsExtension` targets.

To run the unit tests, pick a simulator you have installed:

```sh
xcodebuild test -scheme nook -only-testing:nookTests \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=26.5'
```

## How it's built

Swift 6, SwiftUI, and SwiftData.

| Folder | Contents |
| --- | --- |
| `nook/Models` | People, moments, circles, and their settings |
| `nook/Services` | When to nudge (`RhythmEngine`) and how that becomes notifications (`NotificationScheduler`) |
| `nook/Persistence` | Saving, CSV backup, sample data |
| `nook/Views`, `nook/DesignSystem` | The interface |
| `NookWidgets` | The Quick Capture widget |
| `nookTests` | Unit tests |

`RhythmEngine` is a good place to start reading. It's a pure function of a person's history and the clock, so the slightly irregular nudge dates stay the same across launches and can be tested.

## License

Copyright © 2026 Joshua Rück

Nook is free software under the [GNU General Public License v3.0](LICENSE).
