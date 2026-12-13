import 'package:flutter_test/flutter_test.dart';
import 'package:kirikeni_okwein/data/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('completing a lesson awards full XP once and starts the streak', () async {
    final s = AppState(await SharedPreferences.getInstance());
    s.completeLesson('alphabet_1', ['a', 'b']);
    expect(s.xp, AppState.xpPerLesson);
    expect(s.currentStreak, 1);
    expect(s.learnedCount, 2);
    s.completeLesson('alphabet_1', ['a', 'b']);
    expect(s.xp, AppState.xpPerLesson + AppState.xpPerLesson ~/ 2);
    expect(s.completedLessons, {'alphabet_1'});
  });

  test('answers move items between review boxes', () async {
    final s = AppState(await SharedPreferences.getInstance());
    s.markLearned(['a']);
    expect(s.dueItemIds(), isEmpty, reason: 'new items are due tomorrow');
    s.recordAnswer('a', true);
    expect(s.progress['a']!.box, 2);
    expect(s.progress['a']!.due, s.today + ItemProgress.intervals[2]);
    s.recordAnswer('a', false);
    expect(s.progress['a']!.box, 0);
    expect(s.dueItemIds(), ['a']);
    expect(s.accuracy, .5);
  });

  test('progress survives a restart', () async {
    final prefs = await SharedPreferences.getInstance();
    final s = AppState(prefs)
      ..completeOnboarding(name: 'Ibim', goal: 50)
      ..completeLesson('numbers_1', ['n_one'])
      ..toggleFavourite('n_one')
      ..recordAnswer('n_one', true);
    final restored = AppState(prefs);
    expect(restored.learnerName, 'Ibim');
    expect(restored.dailyGoal, 50);
    expect(restored.onboarded, isTrue);
    expect(restored.xp, s.xp);
    expect(restored.favourites, {'n_one'});
    expect(restored.progress['n_one']!.box, s.progress['n_one']!.box);
    expect(restored.xpToday, s.xpToday);
  });

  test('daily challenge bonus is only given once per day', () async {
    final s = AppState(await SharedPreferences.getInstance());
    s.finishQuiz(correct: 10, total: 10, dailyChallenge: true);
    final after = s.xp;
    s.finishQuiz(correct: 10, total: 10, dailyChallenge: true);
    expect(s.xp, after);
    expect(s.dailyChallengeDone, isTrue);
    expect(s.perfectQuizzes, 2);
  });

  test('reset clears progress but keeps the profile', () async {
    final s = AppState(await SharedPreferences.getInstance())
      ..completeOnboarding(name: 'Tamuno', goal: 30)
      ..completeLesson('x', ['a']);
    s.resetProgress();
    expect(s.xp, 0);
    expect(s.learnedCount, 0);
    expect(s.learnerName, 'Tamuno');
  });
}
