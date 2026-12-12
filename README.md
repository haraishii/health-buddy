# Health Buddy

A wellness app for students: Health Score, weekly analytics, an AI Coach, and logs for food, stress and exercise.

> **Status: connected to the Go backend (October 2026).** Every screen reads its data from the API in `backend/` (sign in, Home, Analytics, AI Coach, Food, Scan Meal, Stress Check, Log Exercise, Profile). The backend's reference data is still DUMMY until the team delivers the data packages. Camera barcode scanning is not built yet (type the number instead).

## Running the app

Requirements: [Flutter SDK](https://docs.flutter.dev/get-started/install), stable channel.

```bash
git clone https://github.com/<org>/health-buddy.git
cd health-buddy
flutter pub get
flutter run -d chrome        # or pick a phone/emulator; needs the backend running (see backend/README.md)
# Another API address: flutter run --dart-define=API_URL=http://10.0.2.2:8080
# Backend on Render: see backend/DEPLOY_RENDER.md
```

The `android/`, `ios/` and `web/` folders are already in the repo, so you do **not** need to run `flutter create`.

### In VS Code

1. Open the repo folder (File → Open Folder). VS Code will suggest the **Flutter** extension; install it.
2. Open **Run and Debug** (Cmd/Ctrl+Shift+D) → choose **Health Buddy · Chrome** or **Health Buddy · Phone / emulator** → press F5.
3. Save a file (Cmd/Ctrl+S) to hot reload. Code is formatted automatically on save.

Seeing *"JDK 17 or higher is required"*? That comes from the Java extension, not Flutter: Extensions → **Language Support for Java** → **Disable (Workspace)**. For Android builds, run this once on a Mac:
`flutter config --jdk-dir="/Applications/Android Studio.app/Contents/jbr/Contents/Home"`

Build an APK: `flutter build apk --release` → `build/app/outputs/flutter-apk/app-release.apk`

## Daily Leaderboard

Players earn up to 100 Daily Points by reaching their own goals for exercise, protein, steps, water and sleep, and by
doing a stress check-in. The ranking starts again every day.

- **Home:** the bar under the Health Score shows your rank and points. Tap it to open the Leaderboard screen.
- **Leaderboard screen:** the top 10, your own position and yesterday's result. **How points work** opens a sheet with
  your points per goal.
- **Profile:** the **Show me on the leaderboard** switch hides you from other players.

The players tagged "Sample" are DUMMY demo data, not real people. Points, ranking, privacy rules and known limitations:
[docs/leaderboard.md](docs/leaderboard.md).

## Team

| Name | Role | Screens |
|---|---|---|
| Erwin (@erwin) | Lead & foundation | Home, Profile, tab bar, navigation |
| Teresa (@teresa) | Data & charts | Analytics, Food, Scan Meal |
| Fadhil (@fadhil) | Interaction & animation | AI Coach, Stress Check, Log Exercise |

## Folder structure

```
lib/
  main.dart            App entry point                     (Erwin)
  app/                 App setup, sign-in check, tab bar   (Erwin)
  theme.dart           Colors, font, motion curves         (Erwin)
  data/api/            API client, data classes, session
  widgets/
    common.dart        Cards, buttons, progress bar, toast (Erwin)
    charts.dart        Score ring, line, bar, radar charts (Teresa)
    animated.dart      FadeUp, PressScale, mascot          (Fadhil)
  features/            One folder per feature (home, food, leaderboard, ...)
assets/fonts/          Figtree (OFL license)
docs/                  Timeline PDF, setup guide, design links, leaderboard rules
tool/make_dartpad.py   Single-file build for dartpad.dev (does not work with the current folders yet)
```

## Timeline

| Milestone | Date | Goal |
|---|---|---|
| M1 · Foundation | Fri Oct 9 | App runs on a phone, theme & tab bar ready |
| M2 · Core screens | Fri Oct 16 | Home, Analytics, AI Coach |
| M3 · All screens | Fri Oct 23 | All 8 screens connected |
| M4 · Release | Fri Oct 30 | APK ready to share |

Task details live in **Issues** and **Projects**. How to contribute: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Design reference

- 8-screen mockup and Animation Flow board: see `docs/`
- Main colors: green `#16A34A`, purple (stress) `#7C3AED`, blue `#2563EB`, orange `#F59E0B`
- Font: Figtree
