import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/app_state.dart';
import '../data/content_repository.dart';
import '../models/content.dart';
import '../widgets/common.dart';
import 'flows.dart';
import 'video_lessons_screen.dart';

class LearnTab extends StatelessWidget {
  const LearnTab({super.key});

  @override
  Widget build(BuildContext context) {
    final content = context.watch<ContentRepository>();
    final state = context.watch<AppState>();
    final totalLessons = content.topics.fold<int>(0, (n, t) => n + t.lessons.length);
    return CustomScrollView(slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        sliver: SliverToBoxAdapter(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Learn', style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text('${state.completedLessons.length} of $totalLessons lessons completed',
                style: TextStyle(color: context.colors.onSurfaceVariant)),
            if (content.videos.isNotEmpty) ...[
              const SizedBox(height: 16),
              Card(
                child: ListTile(
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VideoLessonsScreen())),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  leading: const CircleAvatar(backgroundColor: Color(0x22FF0000), child: Icon(Icons.smart_display_rounded, color: Color(0xFFE53935))),
                  title: const Text('Video lessons', style: TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text('${content.videos.length} lessons from the Wakirike Development Coalition course'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                ),
              ),
            ],
          ]),
        ),
      ),
      for (final group in content.groups) ...[
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverToBoxAdapter(child: SectionHeader(group.title)),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 220,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: .82,
            ),
            delegate: SliverChildListDelegate([
              for (final t in content.topicsInGroup(group.id)) TopicCard(topic: t),
            ]),
          ),
        ),
      ],
      const SliverToBoxAdapter(child: SizedBox(height: 32)),
    ]);
  }
}

class TopicCard extends StatelessWidget {
  final Topic topic;
  const TopicCard({super.key, required this.topic});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final done = topic.lessons.where((l) => state.completedLessons.contains(l.id)).length;
    final complete = done == topic.lessons.length;
    return Card(
      child: InkWell(
        onTap: () => openTopic(context, topic),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Stack(fit: StackFit.expand, children: [
              MediaImage(topic.icon, fallbackColor: topic.color),
              if (complete)
                const Positioned(
                  top: 8,
                  right: 8,
                  child: CircleAvatar(radius: 14, backgroundColor: AppTheme.success, child: Icon(Icons.check_rounded, size: 18, color: Colors.white)),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(topic.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 2),
              Text('${topic.itemCount} words · $done/${topic.lessons.length} lessons',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: done / topic.lessons.length,
                  minHeight: 5,
                  color: topic.color,
                  backgroundColor: topic.color.withValues(alpha: .15),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
