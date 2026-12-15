import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/app_state.dart';
import '../data/content_repository.dart';
import '../services/quiz_engine.dart';
import 'favourites_screen.dart';
import 'flows.dart';

class PracticeTab extends StatelessWidget {
  const PracticeTab({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final content = context.watch<ContentRepository>();
    final due = state.dueItemIds();
    final pool = practicePool(state, content);
    final usingAll = pool.length == content.itemCount;

    return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 32), children: [
      Text('Practice', style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w900)),
      const SizedBox(height: 4),
      Text(
        usingAll
            ? 'Finish a few lessons and practice will focus on your own words.'
            : 'Practising the ${pool.length} words you have learned.',
        style: TextStyle(color: context.colors.onSurfaceVariant),
      ),
      const SizedBox(height: 16),
      _ReviewBanner(dueCount: due.length, learned: state.learnedCount, onTap: () {
        openQuiz(context, title: 'Review', targets: content.itemsFor(due.take(15)), count: 15);
      }),
      const SizedBox(height: 16),
      _PracticeCard(
        icon: Icons.local_fire_department_rounded,
        color: AppTheme.danger,
        title: 'Daily challenge',
        subtitle: state.dailyChallengeDone ? 'Done for today. Come back tomorrow!' : '10 mixed questions · +15 bonus XP',
        done: state.dailyChallengeDone,
        onTap: () => openQuiz(context, title: 'Daily challenge', targets: pool, dailyChallenge: true),
      ),
      _PracticeCard(
        icon: Icons.hearing_rounded,
        color: Colors.indigo,
        title: 'Listening',
        subtitle: 'Hear a word and choose its meaning',
        onTap: () => _withLevel(context, (d) => openQuiz(context,
            title: 'Listening', targets: pool, difficulty: d, kinds: const {QuestionKind.listenPickMeaning})),
      ),
      _PracticeCard(
        icon: Icons.image_search_rounded,
        color: Colors.teal,
        title: 'Picture match',
        subtitle: 'Hear a word and tap the right picture',
        onTap: () => _withLevel(context, (d) => openQuiz(context,
            title: 'Picture match',
            targets: pool.where((i) => i.hasImage).toList(),
            pool: content.allItems.where((i) => i.hasImage).toList(),
            difficulty: d,
            kinds: const {QuestionKind.listenPickImage})),
      ),
      _PracticeCard(
        icon: Icons.graphic_eq_rounded,
        color: Colors.deepOrange,
        title: 'Sound match',
        subtitle: 'Read the meaning, find the right recording',
        onTap: () => _withLevel(context, (d) => openQuiz(context,
            title: 'Sound match', targets: pool, difficulty: d, kinds: const {QuestionKind.meaningPickAudio})),
      ),
      _PracticeCard(
        icon: Icons.record_voice_over_rounded,
        color: Colors.purple,
        title: 'Listen & repeat',
        subtitle: 'Speak along with native recordings',
        onTap: () => openRepeat(context, 'Mixed', (pool.toList()..shuffle()).take(10).toList()),
      ),
      _PracticeCard(
        icon: Icons.music_note_rounded,
        color: Colors.pink,
        title: 'Tone training',
        subtitle: 'Hear how tone changes the meaning',
        onTap: () {
          final tones = content.topicItems('tones');
          openQuiz(context, title: 'Tone training', targets: tones, pool: tones, kinds: const {QuestionKind.listenPickMeaning, QuestionKind.meaningPickAudio});
        },
      ),
      _PracticeCard(
        icon: Icons.favorite_rounded,
        color: Colors.redAccent,
        title: 'Favourites',
        subtitle: state.favourites.isEmpty
            ? 'Tap the heart on any word to save it here'
            : '${state.favourites.length} saved ${state.favourites.length == 1 ? 'word' : 'words'}',
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FavouritesScreen())),
      ),
    ]);
  }

  static Future<void> _withLevel(BuildContext context, void Function(Difficulty) start) async {
    final d = await chooseDifficulty(context);
    if (d != null && context.mounted) start(d);
  }
}

class _ReviewBanner extends StatelessWidget {
  final int dueCount;
  final int learned;
  final VoidCallback onTap;
  const _ReviewBanner({required this.dueCount, required this.learned, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final hasDue = dueCount > 0;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(colors: hasDue ? [AppTheme.amber, Colors.deepOrange] : [AppTheme.green, Colors.teal]),
      ),
      child: Row(children: [
        Icon(hasDue ? Icons.replay_circle_filled_rounded : Icons.check_circle_rounded, color: Colors.white, size: 48),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(hasDue ? '$dueCount words to review' : 'All caught up!',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
            const SizedBox(height: 2),
            Text(
              hasDue
                  ? 'Spaced review moves words into long-term memory.'
                  : learned == 0
                      ? 'Words you learn will come back here for review.'
                      : 'No words are due. New reviews appear as days pass.',
              style: const TextStyle(color: Colors.white),
            ),
          ]),
        ),
        if (hasDue)
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.deepOrange, minimumSize: const Size(0, 44)),
            onPressed: onTap,
            child: const Text('Start'),
          ),
      ]),
    );
  }
}

class _PracticeCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool done;
  const _PracticeCard({required this.icon, required this.color, required this.title, required this.subtitle, required this.onTap, this.done = false});

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: ListTile(
          onTap: onTap,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          leading: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: color.withValues(alpha: .13), borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: color),
          ),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(subtitle),
          trailing: done ? const Icon(Icons.check_circle_rounded, color: AppTheme.success) : const Icon(Icons.chevron_right_rounded),
        ),
      );
}
