# WordWise 📚✨

**WordWise** is an offline-first mobile word puzzle game built with Flutter, inspired by Wordle and designed explicitly to help players expand and master vocabulary through engaging gameplay.

---

## 🌟 Key Features

- **One Word a Day**:
  - Choose 5 letters (6 guesses) or 6 letters (7 guesses) before your first guess; the choice locks until tomorrow.
  - 730 curated words per length, so neither length repeats for two years. Every device gets the same word on the same day.
  - Countdown to the next word, and a numbered share grid (`WordWise #12 4/6`).
- **Vocabulary-First Gameplay**:
  - Real-time definition clues during the game.
  - Comprehensive post-game review with phonetics, parts of speech, examples, and synonyms.
  - Native Text-to-Speech (TTS) audio pronunciation.
- **Personal Word Bank**:
  - Bookmark challenging words to a local study deck.
  - Full-text search across saved words and definitions.
- **Stats & Progress Tracking**:
  - Win percentage, current streak, max streak, and guess distribution histogram. A missed day breaks the streak.
- **Minimal Ink Design**:
  - Distraction-free, flat dark charcoal aesthetic (`#121213`) with smooth 3D tile animations and custom tactile keyboard.
- **Backup & Restore**:
  - Settings can save your Word Bank, stats, streak, history and settings to one JSON file, and restore it on any install. Restoring replaces the current data; if it fails or is interrupted, the current data is put back.
- **100% Offline-First**:
  - Powered by local SQLite dictionary database and Hive key-value storage. No cloud dependencies or logins required.

---

## 📖 Word Data

- `assets/data/words.json` holds the answer lists: `five` and `six`, 730 entries each. Each list's order is its daily play order (day 0 is `GameConstants.scheduleEpoch`), so add new words only at the end, and before the list first wraps around on 30 September 2028.
- Each entry has `word`, `part_of_speech`, `definition` (shown as the in-game clue, so it never contains the word), `phonetic`, `example`, `synonyms` and `difficulty` (1–3).
- `assets/data/valid_guesses.txt` is the list of accepted 5- and 6-letter guesses.
- Edits to `words.json` reach installed apps on their next launch: `WordSync` notices the list changed and updates each word in place (matched by its text), so bookmarks, history and today's game are kept. Removing a word only takes it off the schedule; nothing is deleted.

---

## 🛠️ Tech Stack & Architecture

- **Framework**: [Flutter](https://flutter.dev) (Dart)
- **State Management**: [Riverpod 2.x](https://riverpod.dev) (`flutter_riverpod`, `StateNotifier`)
- **Navigation**: [GoRouter](https://pub.dev/packages/go_router) (`StatefulShellRoute` tabs for Game, Word Bank and Stats)
- **Local Storage**: 
  - [Hive](https://pub.dev/packages/hive_flutter) (Preferences, streaks, game state)
  - [SQLite](https://pub.dev/packages/sqflite) (`sqflite` for curated vocabulary & word bank)
- **Audio & TTS**: [flutter_tts](https://pub.dev/packages/flutter_tts)
- **Typography & Styling**: `Inter`, bundled in `assets/fonts` ([SIL Open Font License](assets/fonts/OFL.txt)); light/dark colors via the `AppPalette` theme extension

---

## 📁 Project Structure

```
lib/
├── core/
│   ├── constants/       # App colors, typography, dimensions, game rules
│   ├── router/          # GoRouter configuration & bottom-tab shell
│   ├── theme/           # Light/dark ThemeData & AppPalette
│   └── utils/           # Haptics, share formatting
├── data/
│   ├── datasources/     # SQLite database & Hive stores
│   ├── models/          # Word, BookmarkedWord, GuessResult models
│   └── repositories/    # Dictionary repository
├── features/
│   ├── game/            # Grid, keyboard, tiles, post-game modal, game logic
│   ├── word_bank/       # Saved vocabulary deck & search
│   ├── stats/           # Stats provider, streak & guess distribution chart
│   ├── settings/        # Theme & haptic toggles, app version
│   ├── onboarding/      # First-launch walkthrough
│   └── how_to_play/     # Rules & tile color guides
└── main.dart            # Application entry point & service bootstrap
```

---

## 🚀 Getting Started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) (3.19.0+)
- Android Studio / Xcode / VS Code
- Android SDK (API 21+) or iOS (12+)

### Installation & Run

1. Clone the repository:
   ```bash
   git clone https://github.com/Janak2401/wordwise.git
   cd wordwise
   ```

2. Install dependencies:
   ```bash
   flutter pub get
   ```

3. Run on connected device / emulator:
   ```bash
   flutter run
   ```

   Debug builds install as a separate app, "WordWise Dev", with its own data.

4. Build Release APK (signed with your key if `android/key.properties` exists, otherwise with the debug key):
   ```bash
   flutter build apk --release
   ```
   *Output location: `build/app/outputs/flutter-apk/app-release.apk`*

---

## 🧪 Testing

Run all unit and widget tests:
```bash
flutter test
```

---

## 📄 License

This project is open source and available under the [MIT License](LICENSE).
