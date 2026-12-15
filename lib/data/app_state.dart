import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/content.dart';
import '../models/subscription.dart';
import '../services/cloud.dart';

/// Days since the epoch in local time; the unit used for streaks and review scheduling.
int dayNumber([DateTime? at]) {
  final d = at ?? DateTime.now();
  return DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
}

/// Spaced-repetition state for one item (Leitner boxes).
class ItemProgress {
  /// 0 = struggling, 1 = just learned ... 5 = mastered.
  int box;
  int due;
  int seen;
  int correct;
  ItemProgress({this.box = 1, required this.due, this.seen = 0, this.correct = 0});

  static const intervals = [0, 1, 2, 4, 8, 16];
  static const maxBox = 5;
  bool get mastered => box >= 4;

  Map<String, dynamic> toJson() => {'b': box, 'd': due, 's': seen, 'c': correct};
  factory ItemProgress.fromJson(Map<String, dynamic> j) =>
      ItemProgress(box: j['b'] as int, due: j['d'] as int, seen: j['s'] as int? ?? 0, correct: j['c'] as int? ?? 0);
}

class AppState extends ChangeNotifier {
  static const _key = 'kirikeni_state_v1';
  static const xpPerLesson = 20;
  static const xpPerCorrect = 5;

  final SharedPreferences? _prefs;
  AppState([this._prefs]) {
    _load();
  }

  // Profile & settings
  String learnerName = '';
  int dailyGoal = 30;
  bool onboarded = false;
  ThemeMode themeMode = ThemeMode.system;
  bool autoplay = true;
  bool soundEffects = true;
  double playbackSpeed = 1.0;
  bool reminderEnabled = false;
  int reminderHour = 19;
  int reminderMinute = 0;
  bool recordVoice = true;
  bool shareUsage = true;
  bool editorMode = false;
  SubscriptionStatus subscription = SubscriptionStatus.free;

  /// Currently authenticated Firebase UID (in-memory only, set by SubscriptionService).
  /// When Cloud is active, a subscription is ONLY valid when logged in and matching this UID.
  String? activeAccountUid;

  // Progress
  int xp = 0;
  int streak = 0;
  int bestStreak = 0;
  int lastActiveDay = 0;
  int answered = 0;
  int correctAnswers = 0;
  int perfectQuizzes = 0;
  int dailyChallengeDay = 0;
  String? lastLessonId;
  final Map<int, int> xpByDay = {};
  final Set<String> completedLessons = {};
  final Set<String> favourites = {};
  final Map<String, ItemProgress> progress = {};

  int get today => dayNumber();
  int get xpToday => xpByDay[today] ?? 0;
  double get dailyGoalProgress => dailyGoal == 0 ? 1 : min(1, xpToday / dailyGoal);
  bool get dailyGoalMet => xpToday >= dailyGoal;
  bool get dailyChallengeDone => dailyChallengeDay == today;

  /// Streak as it stands today: it is broken if the learner missed yesterday.
  int get currentStreak => lastActiveDay >= today - 1 ? streak : 0;
  int get learnedCount => progress.length;
  int get masteredCount => progress.values.where((p) => p.mastered).length;
  double get accuracy => answered == 0 ? 0 : correctAnswers / answered;

  /// XP for the last 7 days, oldest first.
  List<int> get weekXp => [for (var d = today - 6; d <= today; d++) xpByDay[d] ?? 0];

  List<String> dueItemIds({int? limit}) {
    final due = progress.entries.where((e) => e.value.due <= today).toList()
      ..sort((a, b) => a.value.box != b.value.box ? a.value.box - b.value.box : a.value.due - b.value.due);
    final ids = due.map((e) => e.key);
    return (limit == null ? ids : ids.take(limit)).toList();
  }

  bool isLearned(String itemId) => progress.containsKey(itemId);
  bool isFavourite(String itemId) => favourites.contains(itemId);

  /// True ONLY when an authenticated user (when Cloud is active) owns an active,
  /// non-expired Monthly or Annual subscription. Guests are NEVER subscribed.
  bool get isSubscribed {
    if (!subscription.isEntitled) return false;
    if (Cloud.ready) {
      if (activeAccountUid == null || activeAccountUid!.isEmpty) return false;
      if (subscription.ownerUid != activeAccountUid) return false;
    }
    return true;
  }

  /// Only the Introduction lesson (Alphabet · Lesson 1) is free for guests.
  /// All other lessons require an active Monthly or Yearly subscription.
  bool isLessonFree(Lesson lesson) => lesson.topicId == 'alphabet' && lesson.index == 0;
  bool canAccessLesson(Lesson lesson) => isLessonFree(lesson) || isSubscribed;

  double lessonsDone(Iterable<String> lessonIds) {
    final ids = lessonIds.toList();
    if (ids.isEmpty) return 0;
    return ids.where(completedLessons.contains).length / ids.length;
  }

  // ---- Mutations -------------------------------------------------------

  void completeOnboarding({required String name, required int goal}) {
    learnerName = name.trim();
    dailyGoal = goal;
    onboarded = true;
    _commit();
  }

  void addXp(int amount) {
    if (amount <= 0) return;
    xp += amount;
    xpByDay[today] = xpToday + amount;
    _touchStreak();
    _commit();
  }

  void _touchStreak() {
    final t = today;
    if (lastActiveDay == t) return;
    streak = lastActiveDay == t - 1 ? streak + 1 : 1;
    bestStreak = max(bestStreak, streak);
    lastActiveDay = t;
  }

  /// Items studied on a flashcard enter the review schedule.
  void markLearned(Iterable<String> itemIds) {
    for (final id in itemIds) {
      progress.putIfAbsent(id, () => ItemProgress(box: 1, due: today + 1)).seen += 1;
    }
    _commit();
  }

  void completeLesson(String lessonId, Iterable<String> itemIds) {
    final firstTime = completedLessons.add(lessonId);
    lastLessonId = lessonId;
    markLearned(itemIds);
    addXp(firstTime ? xpPerLesson : xpPerLesson ~/ 2);
    Cloud.log('lesson_complete', {'lesson': lessonId, 'first_time': firstTime ? 1 : 0});
  }

  void setLastLesson(String lessonId) {
    lastLessonId = lessonId;
    _commit();
  }

  /// Records a quiz answer and reschedules the item.
  void recordAnswer(String itemId, bool correct) {
    answered++;
    final p = progress.putIfAbsent(itemId, () => ItemProgress(box: 1, due: today));
    p.seen++;
    if (correct) {
      correctAnswers++;
      p.correct++;
      p.box = min(ItemProgress.maxBox, p.box + 1);
    } else {
      p.box = 0;
    }
    p.due = today + ItemProgress.intervals[p.box];
    if (correct) {
      addXp(xpPerCorrect);
    } else {
      _commit();
    }
  }

  void finishQuiz({required int correct, required int total, bool dailyChallenge = false}) {
    Cloud.log('quiz_complete', {'correct': correct, 'total': total, 'daily': dailyChallenge ? 1 : 0});
    if (total > 0 && correct == total) perfectQuizzes++;
    if (dailyChallenge && !dailyChallengeDone) {
      dailyChallengeDay = today;
      addXp(15);
    } else {
      _commit();
    }
  }

  void toggleFavourite(String id) {
    favourites.contains(id) ? favourites.remove(id) : favourites.add(id);
    _commit();
  }

  void setThemeMode(ThemeMode m) => _set(() => themeMode = m);
  void setAutoplay(bool v) => _set(() => autoplay = v);
  void setSoundEffects(bool v) => _set(() => soundEffects = v);
  void setPlaybackSpeed(double v) => _set(() => playbackSpeed = v);
  void setDailyGoal(int v) => _set(() => dailyGoal = v);
  void setLearnerName(String v) => _set(() => learnerName = v.trim());
  void setRecordVoice(bool v) => _set(() => recordVoice = v);
  void setEditorMode(bool v) => _set(() => editorMode = v);
  void setShareUsage(bool v) => _set(() => shareUsage = v);
  void setSubscription(SubscriptionStatus status) => _set(() => subscription = status);
  void setActiveAccountUid(String? uid) {
    if (activeAccountUid == uid) return;
    activeAccountUid = uid;
    if (uid == null || (subscription.ownerUid.isNotEmpty && subscription.ownerUid != uid)) {
      subscription = SubscriptionStatus.free;
    }
    _commit();
  }
  void setReminder({required bool enabled, int? hour, int? minute}) => _set(() {
        reminderEnabled = enabled;
        reminderHour = hour ?? reminderHour;
        reminderMinute = minute ?? reminderMinute;
      });

  void resetProgress() {
    xp = streak = bestStreak = lastActiveDay = answered = correctAnswers = perfectQuizzes = dailyChallengeDay = 0;
    lastLessonId = null;
    xpByDay.clear();
    completedLessons.clear();
    favourites.clear();
    progress.clear();
    _commit();
  }

  /// Clears the current learner's personal session data from this device on sign-out
  /// (keeping device theme/audio settings) and returns the app to the main welcome page.
  void signOutLocalSession() {
    activeAccountUid = null;
    learnerName = '';
    onboarded = false;
    subscription = SubscriptionStatus.free;
    xp = streak = bestStreak = lastActiveDay = answered = correctAnswers = perfectQuizzes = dailyChallengeDay = 0;
    lastLessonId = null;
    xpByDay.clear();
    completedLessons.clear();
    favourites.clear();
    progress.clear();
    _commit();
  }

  void _set(VoidCallback f) {
    f();
    _commit();
  }

  // ---- Persistence -----------------------------------------------------

  void _commit() {
    notifyListeners();
    _prefs?.setString(_key, jsonEncode(_toJson()));
  }

  Map<String, dynamic> _toJson() => {
        'onboarded': onboarded,
        'theme': themeMode.name,
        'autoplay': autoplay,
        'sfx': soundEffects,
        'speed': playbackSpeed,
        'reminder': reminderEnabled,
        'reminderHour': reminderHour,
        'reminderMinute': reminderMinute,
        'recordVoice': recordVoice,
        'shareUsage': shareUsage,
        'editorMode': editorMode,
        'subscription': subscription.toJson(),
        ...progressJson(),
      };

  /// Everything that should follow the learner to another phone (no device settings).
  Map<String, dynamic> progressJson() => {
        'name': learnerName,
        'goal': dailyGoal,
        'xp': xp,
        'streak': streak,
        'bestStreak': bestStreak,
        'lastDay': lastActiveDay,
        'answered': answered,
        'correct': correctAnswers,
        'perfect': perfectQuizzes,
        'challengeDay': dailyChallengeDay,
        'lastLesson': lastLessonId,
        // Keep two months of history; older days are not shown anywhere.
        'xpByDay': {for (final e in xpByDay.entries) if (e.key > today - 60) '${e.key}': e.value},
        'lessons': completedLessons.toList(),
        'favourites': favourites.toList(),
        'progress': {for (final e in progress.entries) e.key: e.value.toJson()},
      };

  void _load() {
    final raw = _prefs?.getString(_key);
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      learnerName = j['name'] as String? ?? '';
      dailyGoal = j['goal'] as int? ?? 30;
      onboarded = j['onboarded'] as bool? ?? false;
      themeMode = ThemeMode.values.asNameMap()[j['theme']] ?? ThemeMode.system;
      reminderEnabled = j['reminder'] as bool? ?? false;
      reminderHour = j['reminderHour'] as int? ?? 19;
      reminderMinute = j['reminderMinute'] as int? ?? 0;
      recordVoice = j['recordVoice'] as bool? ?? true;
      shareUsage = j['shareUsage'] as bool? ?? true;
      editorMode = j['editorMode'] as bool? ?? false;
      if (j['subscription'] is Map) {
        subscription = SubscriptionStatus.fromJson(Map<String, dynamic>.from(j['subscription'] as Map));
      }
      autoplay = j['autoplay'] as bool? ?? true;
      soundEffects = j['sfx'] as bool? ?? true;
      playbackSpeed = (j['speed'] as num?)?.toDouble() ?? 1.0;
      xp = j['xp'] as int? ?? 0;
      streak = j['streak'] as int? ?? 0;
      bestStreak = j['bestStreak'] as int? ?? 0;
      lastActiveDay = j['lastDay'] as int? ?? 0;
      answered = j['answered'] as int? ?? 0;
      correctAnswers = j['correct'] as int? ?? 0;
      perfectQuizzes = j['perfect'] as int? ?? 0;
      dailyChallengeDay = j['challengeDay'] as int? ?? 0;
      lastLessonId = j['lastLesson'] as String?;
      (j['xpByDay'] as Map? ?? {}).forEach((k, v) => xpByDay[int.parse(k as String)] = v as int);
      completedLessons.addAll(List<String>.from(j['lessons'] as List? ?? const []));
      favourites.addAll(List<String>.from(j['favourites'] as List? ?? const []));
      (j['progress'] as Map? ?? {})
          .forEach((k, v) => progress[k as String] = ItemProgress.fromJson(Map<String, dynamic>.from(v as Map)));
    } catch (e) {
      debugPrint('Could not read saved progress: $e');
    }
  }

  // ---- Backup & sync ---------------------------------------------------

  /// Combines progress from another device (or a backup) with this one without losing
  /// anything: totals take the larger value, sets are joined, and for each word the
  /// copy that has been practised more wins.
  void mergeProgress(Map<String, dynamic> other) {
    int i(String k) => (other[k] as num?)?.toInt() ?? 0;
    if (learnerName.isEmpty) learnerName = other['name'] as String? ?? '';
    xp = max(xp, i('xp'));
    final otherDay = i('lastDay');
    if (otherDay > lastActiveDay) {
      streak = i('streak');
      lastActiveDay = otherDay;
    } else if (otherDay == lastActiveDay) {
      streak = max(streak, i('streak'));
    }
    bestStreak = max(bestStreak, max(i('bestStreak'), streak));
    answered = max(answered, i('answered'));
    correctAnswers = max(correctAnswers, i('correct'));
    perfectQuizzes = max(perfectQuizzes, i('perfect'));
    dailyChallengeDay = max(dailyChallengeDay, i('challengeDay'));
    lastLessonId ??= other['lastLesson'] as String?;
    (other['xpByDay'] as Map? ?? {}).forEach((k, v) {
      final day = int.parse(k as String);
      xpByDay[day] = max(xpByDay[day] ?? 0, (v as num).toInt());
    });
    completedLessons.addAll(List<String>.from(other['lessons'] as List? ?? const []));
    favourites.addAll(List<String>.from(other['favourites'] as List? ?? const []));
    (other['progress'] as Map? ?? {}).forEach((k, v) {
      final theirs = ItemProgress.fromJson(Map<String, dynamic>.from(v as Map));
      final mine = progress[k as String];
      if (mine == null || theirs.seen > mine.seen || (theirs.seen == mine.seen && theirs.due > mine.due)) {
        progress[k] = theirs;
      }
    });
    _commit();
  }

  static const _backupPrefix = 'KIRIKENI1:';

  /// A text code holding all progress, for moving to another phone without an account.
  String exportBackup() => _backupPrefix + base64Url.encode(utf8.encode(jsonEncode(progressJson())));

  /// Merges a code from [exportBackup]. Returns false if the text is not a valid code.
  bool importBackup(String code) {
    final text = code.trim().replaceAll(RegExp(r'\s'), '');
    if (!text.startsWith(_backupPrefix)) return false;
    try {
      final json = jsonDecode(utf8.decode(base64Url.decode(text.substring(_backupPrefix.length))));
      if (json is! Map<String, dynamic>) return false;
      mergeProgress(json);
      return true;
    } catch (_) {
      return false;
    }
  }
}
