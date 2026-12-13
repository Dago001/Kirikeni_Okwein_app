# Kirikeni Okwèin 2.0

Offline-first app for learning the Wakirike (Okrika) language. It's a rebuild of the Kirikeni Okwèin v1.2 Android app, made with the Wakirike Development Coalition.

Every word, phrase and letter has a recording by a native speaker. Learners match those recordings to meanings and pictures, so the app works now, before written Kirikeni spellings have been verified.

## Features

| Area | What it does |
|---|---|
| Onboarding | Welcome, learner name, daily XP goal |
| Home | Daily goal ring, streak, continue-learning card, review reminder, daily challenge, word of the day, topic carousel |
| Learn | 29 topics in 6 groups, 129 lessons, progress per topic |
| Lessons | Flashcards with picture, native audio, slow playback, alternative recordings and example sentences; autoplay; favourites |
| Quizzes | Listen → pick picture, listen → pick meaning, meaning → pick recording; Easy/Medium/Hard; instant feedback; results with "practise my mistakes" |
| Review | Leitner spaced repetition. Correct answers push a word further out, mistakes bring it back the same day |
| Practice | Daily challenge (+15 XP bonus), listening, picture match, sound match, listen & repeat speaking drill, tone training, favourites |
| Words | Searchable list of all 1,047 items, with topic, picture and favourite filters |
| Profile | Level, streaks, words learned and mastered, accuracy, weekly XP chart, 10 achievements |
| Settings | Name, daily goal, light/dark/auto theme, autoplay, sound effects, playback speed, reset progress |
| Daily reminder | Local notification at a time the learner chooses (Android and iOS app) |
| Record your voice | Listen & repeat records the learner, then plays the native speaker and the learner back to back. Recordings stay on the device |
| Video lessons | The Wakirike Development Coalition's YouTube course, linked from matching topics and listed in Learn |
| Backup & sync | Backup code to move progress without an account. With Firebase: email sign-in and automatic sync across phones |
| Content editor | Editor mode for native speakers: correct English labels, add Kirikeni spellings and notes, export/import CSV. With Firebase: approved editors publish corrections to every learner |
| Crash reports & analytics | With Firebase: Crashlytics and Analytics, with an opt-out in Settings |

Progress is saved on the device (`shared_preferences`).

## Content

- `assets/audio/`: 1,159 recordings extracted from the v1.2 APK. All of them are used: 1,047 learning items, 107 example sentences, 2 alternative takes and 3 UI sounds.
- `assets/images/`: pictures extracted from the APK. 424 items have a picture.
- `assets/content/content.json`: the content database the app reads. **It is generated, so don't edit it by hand.**
- `tools/build_content.py`: generates `content.json` and `docs/media_catalog.csv/.json`. It sorts every recording into a topic in teaching order, gives it an English label and links its picture and example sentences. It **fails** if any audio file is unassigned or used twice.
- `tools/translations.csv`: one row per item with an empty `kirikeni` column.

### Adding verified Kirikeni spellings

Do not invent spellings from English file names. Fill them only from verified sources reviewed by native speakers.

1. Fill the `kirikeni` (and `reviewed_by`) columns in `tools/translations.csv`.
2. Run `python tools/build_content.py`.
3. The app shows the spelling everywhere, and search finds it. Items without one show "Listen for the Kirikeni".

### Adding new recordings

Put the `.mp3` in `assets/audio/` (and a picture in `assets/images/` if there is one). Add a `stem = English label` line to the right topic in `ITEMS` in `tools/build_content.py`, then rerun the script. Files ending in `_sentence` or `_sent` attach automatically to their base word as example sentences.

## Run

Requires Flutter 3.24+.

```bash
flutter pub get
flutter run            # Android / iOS device or emulator
flutter run -d chrome  # web
flutter test           # unit + widget tests
```

Audio uses `just_audio`, which supports Android, iOS, macOS and web. Windows and Linux desktop are not targets.

## Cloud features (Firebase)

Without Firebase the app works fully offline. The backup code, local content edits, CSV export, reminders, voice recording and video links all work. Account sync, published content corrections, crash reports and analytics switch on once the app is connected to a Firebase project.

**One-time setup** (free Spark plan is enough to start):

1. Create a project at https://console.firebase.google.com.
2. In the console, turn on:
   - **Authentication**, with the **Email/Password** sign-in method
   - **Firestore Database**, in production mode
   - **Crashlytics** and **Analytics**
3. On your computer:
   ```bash
   npm i -g firebase-tools
   dart pub global activate flutterfire_cli
   firebase login
   flutterfire configure          # pick the project; choose android, ios, web
   firebase deploy --only firestore:rules
   ```
   `flutterfire configure` replaces `lib/firebase_options.dart`, adds `google-services.json` and the Crashlytics Gradle plugin, and links the app to your project.
4. Rebuild the app (`flutter build apk --release`, `flutter build web --release`).

**Approving content editors:** an editor creates an account in the app (Settings, then Backup & sync). In the Firebase console, copy their User UID from Authentication, then in Firestore create a document `editors/<that UID>` (fields can be empty). Their edits then publish to everyone. Rules in `firestore.rules` stop anyone else from publishing, and learners can only read and write their own progress.

**Privacy:** usage statistics and crash reports contain no names, emails or recordings. Learners can turn them off in Settings, then Privacy. Voice recordings never leave the phone. If you publish on Google Play, declare analytics and crash data in the Data safety form and mention them in your privacy policy.

**Moving content edits into a release:** in the app, open the Content editor menu and choose "Copy edits as CSV". Paste the result over `tools/translations.csv`, then run `python tools/build_content.py`. Edits become part of the bundled content, so they also work for learners who are offline.

## Sharing with testers

### Android install file (APK)

```bash
flutter build apk --release
# → build/app/outputs/flutter-apk/app-release.apk
```

Send the APK by WhatsApp, email or Google Drive. Testers tap it and allow "install unknown apps" when Android asks.

### Website: Netlify

`netlify.toml` is set up already.

- **No tools needed:** run `flutter build web --release`, then drag the `build/web` folder onto https://app.netlify.com/drop.
- **Command line:** `npm i -g netlify-cli`, then `netlify login`, `netlify init` (first time only) and `netlify deploy --prod`.
- **Git-connected site:** Netlify installs Flutter and builds the site itself, using the command in `netlify.toml`.

### Website: Firebase Hosting

`firebase.json` is set up already.

```bash
npm i -g firebase-tools
firebase login
firebase use --add          # first time: pick or create your Firebase project
flutter build web --release
firebase deploy --only hosting
```

Both configs send every path to the app and cache recordings and pictures for a week. App code always revalidates, so testers get updates straight away.

### Release signing (needed for Google Play)

Until a release key exists, release builds are signed with the debug key. That's fine for passing the APK to testers, but Google Play won't accept it. Android also refuses to install a build signed with a different key over an existing one, so testers will need to uninstall once when you switch to the real key.

1. Create a key once and store it somewhere safe. Losing it means you can't update the app on Play.
   ```bash
   keytool -genkey -v -keystore %USERPROFILE%\kirikeni-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. Create `android/key.properties`. It is git-ignored and must never be shared.
   ```properties
   storePassword=<password>
   keyPassword=<password>
   keyAlias=upload
   storeFile=C:\\Users\\<you>\\kirikeni-upload.jks
   ```
3. For Play, build an app bundle with `flutter build appbundle --release`.

## Project layout

```
lib/
  main.dart                 app bootstrap, providers, theme mode
  core/app_theme.dart       light/dark themes (Wakirike indigo & green)
  models/content.dart       Topic, Lesson, LearningItem
  data/content_repository.dart  loads content.json, lookup, search
  data/app_state.dart       progress, streaks, spaced repetition, settings (persisted)
  data/achievements.dart
  services/audio_service.dart   pronunciation + sound effects
  services/quiz_engine.dart     question generation
  screens/                  onboarding, shell + 5 tabs, topic, lesson, quiz, repeat, favourites, settings, about
  widgets/                  shared UI (audio button, item tiles/detail sheet, stat cards…)
test/                       content integrity, quiz engine, app state, end-to-end widget flows
tools/build_content.py      content pipeline
```

`res/` holds the raw Android resources from the APK, kept for reference only. The app uses `assets/`.

## Next production phases

1. Import verified Kirikeni spellings (`tools/translations.csv`).
2. Release setup: create the signing key (see "Release signing"), store listings and screenshots.
3. Connect Firebase (see "Cloud features") and approve the first content editors.
4. AI tutor behind a secure server endpoint.
5. CI/CD for automatic builds.
