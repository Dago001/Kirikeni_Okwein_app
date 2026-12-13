import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/app_state.dart';
import '../data/content_repository.dart';
import '../models/content.dart';
import '../services/quiz_engine.dart';
import '../widgets/common.dart';
import '../widgets/item_widgets.dart';
import 'flows.dart';
import 'video_lessons_screen.dart';

class TopicScreen extends StatelessWidget {
  final Topic topic;
  const TopicScreen({super.key, required this.topic});

  @override
  Widget build(BuildContext context) {
    final content = context.watch<ContentRepository>();
    final state = context.watch<AppState>();
    final items = content.topicItems(topic.id);
    final done = topic.lessons.where((l) => state.completedLessons.contains(l.id)).length;
    final learned = items.where((i) => state.isLearned(i.id)).length;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        body: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            SliverAppBar(
              pinned: true,
              expandedHeight: 220,
              backgroundColor: topic.color,
              foregroundColor: Colors.white,
              iconTheme: const IconThemeData(color: Colors.white),
              title: Text(topic.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 22)),
              flexibleSpace: FlexibleSpaceBar(
                background: Stack(fit: StackFit.expand, children: [
                  MediaImage(topic.icon, fallbackColor: Colors.white),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black26, topic.color.withValues(alpha: .95)],
                      ),
                    ),
                  ),
                ]),
              ),
              bottom: TabBar(
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white70,
                indicatorColor: Colors.white,
                dividerColor: Colors.transparent,
                tabs: [Tab(text: 'Lessons (${topic.lessons.length})'), Tab(text: 'Words (${items.length})')],
              ),
            ),
          ],
          body: TabBarView(children: [
            ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
              Text(topic.subtitle, style: TextStyle(color: context.colors.onSurfaceVariant)),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: StatCard(label: 'Lessons done', value: '$done/${topic.lessons.length}', icon: Icons.task_alt_rounded, color: topic.color)),
                const SizedBox(width: 12),
                Expanded(child: StatCard(label: 'Words learned', value: '$learned/${items.length}', icon: Icons.school_rounded, color: topic.color)),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final d = await chooseDifficulty(context);
                      if (d == null || !context.mounted) return;
                      openQuiz(context, title: '${topic.title} quiz', targets: items, pool: items, difficulty: d);
                    },
                    icon: const Icon(Icons.quiz_rounded),
                    label: const Text('Topic quiz'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => openRepeat(context, topic.title, items),
                    icon: const Icon(Icons.record_voice_over_rounded),
                    label: const Text('Listen & repeat'),
                  ),
                ),
              ]),
              for (final video in content.videosFor(topic.id)) ...[
                const SizedBox(height: 12),
                VideoCard(video: video, compact: true),
              ],
              const SizedBox(height: 16),
              for (final lesson in topic.lessons) _LessonCard(lesson: lesson, topic: topic),
            ]),
            ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              itemCount: items.length,
              itemBuilder: (context, i) => ItemTile(items[i]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _LessonCard extends StatelessWidget {
  final Lesson lesson;
  final Topic topic;
  const _LessonCard({required this.lesson, required this.topic});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final content = context.watch<ContentRepository>();
    final items = content.itemsFor(lesson.itemIds);
    final complete = state.completedLessons.contains(lesson.id);
    final locked = !state.canAccessLesson(lesson);
    final preview = items.take(4).map((i) => i.glyph ?? i.english).join(', ');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: () => openLesson(context, lesson),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: complete
                  ? AppTheme.success
                  : locked
                      ? context.colors.surfaceContainerHighest
                      : topic.color.withValues(alpha: .14),
              child: complete
                  ? const Icon(Icons.check_rounded, color: Colors.white)
                  : locked
                      ? Icon(Icons.lock_outline_rounded, color: context.colors.onSurfaceVariant, size: 20)
                      : Text('${lesson.index + 1}', style: TextStyle(color: topic.color, fontWeight: FontWeight.w900)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(lesson.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                  if (!state.isSubscribed && state.isLessonFree(lesson)) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: AppTheme.success.withValues(alpha: .14), borderRadius: BorderRadius.circular(10)),
                      child: const Text('FREE', style: TextStyle(color: AppTheme.success, fontWeight: FontWeight.w800, fontSize: 10)),
                    ),
                  ],
                ]),
                const SizedBox(height: 2),
                Text(
                  locked ? 'Subscribe to unlock · $preview${items.length > 4 ? '…' : ''}' : '$preview${items.length > 4 ? '…' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.colors.onSurfaceVariant),
                ),
              ]),
            ),
            if (locked)
              Icon(Icons.lock_rounded, color: context.colors.primary)
            else if (complete)
              IconButton(
                tooltip: 'Quiz this lesson',
                icon: const Icon(Icons.quiz_outlined),
                onPressed: () => openQuiz(context,
                    title: '${topic.title} · ${lesson.title}',
                    targets: items,
                    pool: content.topicItems(topic.id),
                    count: items.length,
                    difficulty: Difficulty.easy),
              )
            else
              const Icon(Icons.play_circle_fill_rounded, size: 32),
          ]),
        ),
      ),
    );
  }
}
