# Kirikeni Okwèin 2.0 architecture

## Mobile (implemented)

Flutter + Dart, offline-first. Everything ships in the app bundle.

| Layer | Implementation |
|---|---|
| Presentation | `lib/screens`, `lib/widgets`, Material 3, light/dark themes |
| State | `provider`. `AppState` (ChangeNotifier) holds progress and settings |
| Persistence | `shared_preferences`, one JSON document (`kirikeni_state_v1`) |
| Content | `assets/content/content.json`, loaded once at startup by `ContentRepository` |
| Media | Bundled audio (`just_audio`) and images |

### Content model

```
TopicGroup → Topic → Lesson → LearningItem
LearningItem: id, type (letter|number|word|phrase|sentence), english, kirikeni,
              audio, sentences[], altAudio[], image, glyph
```

`tools/build_content.py` generates `content.json` from the media folders, a curated topic map and `tools/translations.csv`. It replaces the old one-class-per-topic approach with a data-driven lesson engine.

### Learning engine

- **Lessons**: flashcards. Finishing a lesson marks its items as learned (Leitner box 1, due tomorrow) and awards XP.
- **Quizzes** (`QuizEngine`): three question kinds that never need written Kirikeni. Distractors prefer the same item type, and picture questions never repeat a picture.
- **Spaced repetition** (`ItemProgress`): boxes 0–5 with intervals of 0, 1, 2, 4, 8 and 16 days. A correct answer moves the item up one box. A wrong answer resets it to box 0, due today.
- **XP and streaks**: 20 XP for a new lesson (10 for a repeat), 5 per correct answer, 15 for the daily challenge, 2 per confident word in listen & repeat. The streak continues if the learner earns XP on consecutive days.

### Services (`lib/services`)

| Service | Role |
|---|---|
| `cloud.dart` | Firebase bootstrap; analytics events and Crashlytics, gated on configuration and the learner's consent |
| `sync_service.dart` | Email sign-in; merges and uploads progress to `users/{uid}` a few seconds after changes |
| `content_editor.dart` | Content corrections: local edits, published `content_overrides` (incremental download), CSV export/import |
| `reminder_service.dart` | Daily local notification (`flutter_local_notifications`, time-zone aware) |
| `voice_recorder.dart` | Listen & repeat recording (`record`); temp file on phones, blob URL on web |

Content precedence: bundled `content.json`, then published corrections, then unpublished edits on this device (newest wins).

Progress merge rule (sync and backup codes): totals take the maximum, lesson and favourite sets are joined, and for each item the copy with more practice wins. No progress is ever lost, but removing a favourite on one phone does not remove it on another.

## Backend

Implemented with Firebase (Auth, Firestore, Crashlytics, Analytics); see README "Cloud features" and `firestore.rules`.

A future Laravel REST API + PostgreSQL backend could replace it with these core tables: users, profiles, topics, lessons, vocabulary, sentences, media, quizzes, quiz_questions, quiz_options, attempts, progress, favourites, streaks, downloads, sync_queue, audit_logs.

## AI boundary

The mobile app must never contain a provider secret. AI requests go through a server-side endpoint (for example a Firebase Cloud Function or the Laravel API), which applies authentication, rate limits, logging and usage limits before calling an AI provider.
