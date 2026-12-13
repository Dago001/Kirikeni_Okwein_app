import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/app_state.dart';
import '../data/content_repository.dart';
import '../models/content.dart';
import '../services/quiz_engine.dart';
import 'lesson_screen.dart';
import 'quiz_screen.dart';
import 'repeat_screen.dart';
import 'subscription_screen.dart';
import 'topic_screen.dart';

/// The lesson the learner should do next: the unfinished one they started,
/// otherwise the first unfinished lesson after it (preferring free lessons when
/// not subscribed), otherwise the first lesson.
Lesson suggestedLesson(AppState state, ContentRepository content) {
  final all = [for (final t in content.topics) ...t.lessons];
  final accessible = state.isSubscribed ? all : all.where(state.canAccessLesson).toList();
  final pool = accessible.isEmpty ? all : accessible;
  final last = state.lastLessonId == null ? null : content.lesson(state.lastLessonId!);
  if (last != null) {
    if (!state.completedLessons.contains(last.id) && state.canAccessLesson(last)) return last;
    final start = pool.indexWhere((l) => l.id == last.id);
    if (start != -1) {
      for (var i = 1; i <= pool.length; i++) {
        final l = pool[(start + i) % pool.length];
        if (!state.completedLessons.contains(l.id)) return l;
      }
    }
  }
  return pool.firstWhere((l) => !state.completedLessons.contains(l.id), orElse: () => pool.first);
}

Future<void> openTopic(BuildContext context, Topic topic) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => TopicScreen(topic: topic)));

Future<void> openSubscription(BuildContext context, {Lesson? lockedLesson}) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => SubscriptionScreen(lockedLesson: lockedLesson)));

Future<void> openLesson(BuildContext context, Lesson lesson) async {
  final state = context.read<AppState>();
  if (!state.canAccessLesson(lesson)) {
    final unlocked = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => SubscriptionScreen(lockedLesson: lesson)),
    );
    if (unlocked != true || !context.mounted || !context.read<AppState>().canAccessLesson(lesson)) {
      return;
    }
  }
  context.read<AppState>().setLastLesson(lesson.id);
  await Navigator.push(context, MaterialPageRoute(builder: (_) => LessonScreen(lesson: lesson)));
}

/// Builds a quiz and opens it. Shows a message instead when there is not enough material.
Future<void> openQuiz(
  BuildContext context, {
  required String title,
  required List<LearningItem> targets,
  List<LearningItem>? pool,
  int count = 10,
  Difficulty difficulty = Difficulty.medium,
  Set<QuestionKind> kinds = const {...QuestionKind.values},
  bool dailyChallenge = false,
  bool replace = false,
}) {
  final content = context.read<ContentRepository>();
  final questions = QuizEngine().build(
    targets: targets,
    pool: pool ?? content.allItems.toList(),
    count: count,
    difficulty: difficulty,
    kinds: kinds,
  );
  if (questions.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Not enough words for this quiz yet.')));
    return Future.value();
  }
  final route = MaterialPageRoute<void>(
    builder: (_) => QuizScreen(title: title, questions: questions, dailyChallenge: dailyChallenge),
  );
  return replace ? Navigator.pushReplacement(context, route) : Navigator.push(context, route);
}

Future<void> openRepeat(BuildContext context, String title, List<LearningItem> items) {
  if (items.isEmpty) return Future.value();
  return Navigator.push(context, MaterialPageRoute(builder: (_) => RepeatScreen(title: title, items: items)));
}

Future<Difficulty?> chooseDifficulty(BuildContext context) => showModalBottomSheet<Difficulty>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Choose a level', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            for (final d in Difficulty.values)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                color: context.colors.surfaceContainerHighest.withValues(alpha: .5),
                child: ListTile(
                  onTap: () => Navigator.pop(context, d),
                  leading: Image.asset(d.image, width: 40, height: 40, errorBuilder: (_, __, ___) => const Icon(Icons.speed)),
                  title: Text(d.label, style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text('${d.options} answer choices'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                ),
              ),
          ]),
        ),
      ),
    );

/// Items for general practice: the learner's own words once they have enough, otherwise everything.
List<LearningItem> practicePool(AppState state, ContentRepository content, {int minimum = 12}) {
  final learned = content.itemsFor(state.progress.keys);
  return learned.length >= minimum ? learned : content.allItems.toList();
}
