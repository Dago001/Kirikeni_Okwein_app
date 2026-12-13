import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/app_state.dart';
import '../data/content_repository.dart';
import '../models/content.dart';
import '../widgets/common.dart';
import '../widgets/item_widgets.dart';
import 'flows.dart';
import 'shell_screen.dart';

class HomeTab extends StatelessWidget {
  const HomeTab({super.key});

  String _greeting() {
    final h = DateTime.now().hour;
    return h < 12 ? 'Good morning' : h < 17 ? 'Good afternoon' : 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final content = context.watch<ContentRepository>();
    final next = suggestedLesson(state, content);
    final nextTopic = content.topic(next.topicId)!;
    final due = state.dueItemIds();
    final wotd = _wordOfTheDay(content, state.today);

    return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 32), children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_greeting(), style: TextStyle(color: context.colors.onSurfaceVariant)),
            Text(state.learnerName.isEmpty ? 'Welcome back' : state.learnerName,
                style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
          ]),
        ),
        _StreakChip(streak: state.currentStreak),
      ]),
      const SizedBox(height: 20),
      _DailyGoalCard(state: state),
      const SizedBox(height: 12),
      _ContinueCard(lesson: next, topic: nextTopic),
      if (due.isNotEmpty) ...[
        const SizedBox(height: 12),
        _ActionCard(
          icon: Icons.replay_rounded,
          color: AppTheme.amber,
          title: 'Review ${due.length} ${due.length == 1 ? 'word' : 'words'}',
          subtitle: 'Words fade without practice. Refresh them now.',
          onTap: () => openQuiz(context,
              title: 'Review', targets: content.itemsFor(due.take(15)), count: 15),
        ),
      ],
      if (!state.dailyChallengeDone) ...[
        const SizedBox(height: 12),
        _ActionCard(
          icon: Icons.local_fire_department_rounded,
          color: AppTheme.danger,
          title: 'Daily challenge',
          subtitle: '10 questions for +15 bonus XP',
          onTap: () => openQuiz(context,
              title: 'Daily challenge', targets: practicePool(state, content), dailyChallenge: true),
        ),
      ],
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: StatCard(label: 'Total XP', value: '${state.xp}', icon: Icons.bolt_rounded, color: AppTheme.amber)),
        const SizedBox(width: 12),
        Expanded(child: StatCard(label: 'Words learned', value: '${state.learnedCount}', icon: Icons.school_rounded, color: AppTheme.green)),
      ]),
      if (wotd != null) ...[
        const SectionHeader('Word of the day'),
        _WordOfTheDay(item: wotd),
      ],
      SectionHeader('Topics', action: 'See all', onAction: () => ShellScreen.goTo(context, ShellScreen.learnTab)),
      SizedBox(
        height: 150,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: content.topics.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (context, i) => _MiniTopicCard(topic: content.topics[i]),
        ),
      ),
    ]);
  }

  static LearningItem? _wordOfTheDay(ContentRepository content, int day) {
    final pictured = content.allItems.where((i) => i.hasImage && i.type == ItemType.word).toList();
    if (pictured.isEmpty) return null;
    return pictured[(day * 7919) % pictured.length];
  }
}

class _StreakChip extends StatelessWidget {
  final int streak;
  const _StreakChip({required this.streak});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Day streak',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: (streak > 0 ? Colors.orange : context.colors.outline).withValues(alpha: .14),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.local_fire_department_rounded, color: streak > 0 ? Colors.orange : context.colors.outline, size: 20),
            const SizedBox(width: 4),
            Text('$streak', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          ]),
        ),
      );
}

class _DailyGoalCard extends StatelessWidget {
  final AppState state;
  const _DailyGoalCard({required this.state});
  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            ProgressRing(
              value: state.dailyGoalProgress,
              size: 64,
              color: state.dailyGoalMet ? AppTheme.success : context.colors.primary,
              child: Icon(state.dailyGoalMet ? Icons.check_rounded : Icons.flag_rounded,
                  color: state.dailyGoalMet ? AppTheme.success : context.colors.primary),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(state.dailyGoalMet ? 'Daily goal reached!' : 'Daily goal',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 4),
                Text('${state.xpToday} / ${state.dailyGoal} XP today', style: TextStyle(color: context.colors.onSurfaceVariant)),
              ]),
            ),
          ]),
        ),
      );
}

class _ContinueCard extends StatelessWidget {
  final Lesson lesson;
  final Topic topic;
  const _ContinueCard({required this.lesson, required this.topic});
  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final progress = state.lessonsDone(topic.lessons.map((l) => l.id));
    final started = state.completedLessons.isNotEmpty || state.lastLessonId != null;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: [context.colors.primary, Color.lerp(context.colors.primary, topic.color, .55)!],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      padding: const EdgeInsets.all(20),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(started ? 'Continue learning' : 'Start your first lesson',
                style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(topic.title, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
            Text('${lesson.title} of ${topic.lessons.length} · ${lesson.itemIds.length} words',
                style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                backgroundColor: Colors.white24,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () => openLesson(context, lesson),
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(started ? 'Continue' : 'Start'),
            ),
          ]),
        ),
        const SizedBox(width: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: SizedBox.square(dimension: 84, child: MediaImage(topic.icon, fallbackColor: Colors.white)),
        ),
      ]),
    );
  }
}

class _ActionCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _ActionCard({required this.icon, required this.color, required this.title, required this.subtitle, required this.onTap});
  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          onTap: onTap,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          leading: CircleAvatar(backgroundColor: color.withValues(alpha: .14), child: Icon(icon, color: color)),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right_rounded),
        ),
      );
}

class _WordOfTheDay extends StatelessWidget {
  final LearningItem item;
  const _WordOfTheDay({required this.item});
  @override
  Widget build(BuildContext context) {
    final topic = context.watch<ContentRepository>().topic(item.topicId);
    return Card(
      child: InkWell(
        onTap: () => showItemDetail(context, item),
        child: Row(children: [
          SizedBox(width: 110, height: 110, child: MediaImage(item.image)),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(topic?.title ?? '', style: TextStyle(color: topic?.color, fontWeight: FontWeight.w700, fontSize: 12)),
                const SizedBox(height: 2),
                Text(item.english, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20)),
                const SizedBox(height: 4),
                KirikeniText(item),
              ]),
            ),
          ),
          Padding(padding: const EdgeInsets.only(right: 14), child: AudioButton(item.audio, size: 52)),
        ]),
      ),
    );
  }
}

class _MiniTopicCard extends StatelessWidget {
  final Topic topic;
  const _MiniTopicCard({required this.topic});
  @override
  Widget build(BuildContext context) {
    final done = context.watch<AppState>().lessonsDone(topic.lessons.map((l) => l.id));
    return SizedBox(
      width: 120,
      child: Card(
        child: InkWell(
          onTap: () => openTopic(context, topic),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: MediaImage(topic.icon, fallbackColor: topic.color)),
            LinearProgressIndicator(value: done, minHeight: 4, color: topic.color, backgroundColor: topic.color.withValues(alpha: .15)),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(topic.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
      ),
    );
  }
}
