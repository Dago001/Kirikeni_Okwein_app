import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_theme.dart';
import '../data/content_repository.dart';
import '../models/content.dart';
import '../services/cloud.dart';
import 'flows.dart';

/// Opens a video lesson in the YouTube app or browser.
Future<void> openVideo(BuildContext context, VideoLesson video) async {
  Cloud.log('video_open', {'video': video.id});
  final ok = await launchUrl(video.url, mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Could not open YouTube. The lesson is at ${video.url}')),
    );
  }
}

/// The Wakirike Development Coalition's video course, in order.
class VideoLessonsScreen extends StatelessWidget {
  const VideoLessonsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final content = context.watch<ContentRepository>();
    return Scaffold(
      appBar: AppBar(title: const Text('Video lessons')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        Text(
          'A weekly course from the Wakirike Development Coalition, taught by native speakers. '
          'Videos open in YouTube and need an internet connection.',
          style: TextStyle(color: context.colors.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        for (final v in content.videos) ...[
          VideoCard(video: v, topic: v.topicId == null ? null : content.topic(v.topicId!)),
          const SizedBox(height: 12),
        ],
      ]),
    );
  }
}

class VideoCard extends StatelessWidget {
  final VideoLesson video;
  final Topic? topic;
  final bool compact;
  const VideoCard({super.key, required this.video, this.topic, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: context.colors.primary.withValues(alpha: .12),
      child: Icon(Icons.ondemand_video_rounded, color: context.colors.primary, size: 36),
    );
    final thumb = Stack(fit: StackFit.expand, children: [
      if (video.thumbnail.isEmpty)
        placeholder
      else
        Image.network(
          video.thumbnail,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => placeholder,
        ),
      Center(
        child: CircleAvatar(
          radius: 22,
          backgroundColor: video.isUploaded ? context.colors.primary : const Color(0xDDFF0000),
          child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 30),
        ),
      ),
    ]);
    final sourceLabel = video.isUploaded ? 'Watch uploaded video' : 'Watch on YouTube';
    return Card(
      child: InkWell(
        onTap: () => openVideo(context, video),
        child: compact
            ? Row(children: [
                SizedBox(width: 130, child: AspectRatio(aspectRatio: 16 / 9, child: thumb)),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(video.title, style: const TextStyle(fontWeight: FontWeight.w800), maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text(sourceLabel, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
                    ]),
                  ),
                ),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                AspectRatio(aspectRatio: 16 / 9, child: thumb),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(video.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                        const SizedBox(height: 2),
                        Text(topic == null ? sourceLabel : 'Goes with the ${topic!.title} topic',
                            style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
                      ]),
                    ),
                    if (topic != null)
                      TextButton(onPressed: () => openTopic(context, topic!), child: const Text('Practise')),
                  ]),
                ),
              ]),
      ),
    );
  }
}
