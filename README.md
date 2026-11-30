# Brain

A personal, minimal Android app to stay current every day:

- **Geopolitics** — India first, then world
- **AI & Tech** — AI, cybersecurity, general tech
- **Money** — Indian markets, economy, global
- **Mind** — psychology facts, brain-science news, Wikipedia's daily read
- **Word of the day** — meaning, pronunciation and a simple example sentence

All content comes from free RSS feeds and public APIs (no keys, no backend), so the
app stays fresh without updates. Articles open in a built-in reader view, and a daily
notification delivers a morning brief.

## Project layout

| File | What it does |
|---|---|
| `lib/sources.dart` | Every feed URL and keyword filter — edit this when a source breaks |
| `lib/data.dart` | Fetching, RSS/Atom parsing, caching, word-of-the-day parsing |
| `lib/content.dart` | Bundled psychology facts and offline fallback words |
| `lib/reader.dart` | In-app reader: article extraction + web view fallback |
| `lib/notify.dart` | Daily brief notification scheduling |
| `lib/main.dart` | UI: Today, topic tabs, Mind, settings sheet |

## Build

```sh
flutter pub get
flutter build apk --release --split-per-abi
# phone APK: build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

## Health checks (hit live feeds)

```sh
flutter test test/live_feeds_test.dart   # every feed returns fresh items
flutter test test/extract_test.dart      # reader extraction per source
```
