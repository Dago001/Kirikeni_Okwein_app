import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/app_state.dart';
import '../data/content_repository.dart';
import '../models/content.dart';
import '../screens/content_editor_screen.dart';
import 'common.dart';

/// Shows the verified Kirikeni spelling, or a clear note that the recording is the reference.
class KirikeniText extends StatelessWidget {
  final LearningItem item;
  final TextStyle? style;
  final TextAlign? align;
  const KirikeniText(this.item, {super.key, this.style, this.align});

  @override
  Widget build(BuildContext context) {
    if (item.hasKirikeni) {
      return Text(item.kirikeni, textAlign: align, style: style ?? TextStyle(color: context.colors.secondary, fontWeight: FontWeight.w700));
    }
    return Text('Listen for the Kirikeni',
        textAlign: align, style: TextStyle(color: context.colors.onSurfaceVariant, fontStyle: FontStyle.italic, fontSize: 12));
  }
}

class ItemThumb extends StatelessWidget {
  final LearningItem item;
  final double size;
  const ItemThumb(this.item, {super.key, this.size = 52});

  @override
  Widget build(BuildContext context) {
    final topic = context.watch<ContentRepository>().topic(item.topicId);
    final color = topic?.color ?? context.colors.primary;
    Widget child;
    if (item.hasImage) {
      child = MediaImage(item.image, fallbackColor: color);
    } else {
      child = Container(
        color: color.withValues(alpha: .12),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(4),
        child: Text(
          item.glyph ?? _initials(item.english),
          textAlign: TextAlign.center,
          style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: size * .3),
        ),
      );
    }
    return ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox.square(dimension: size, child: child));
  }

  static String _initials(String s) {
    final cleaned = s.replaceAll(RegExp(r'[^A-Za-z0-9 ]'), '').trim();
    if (cleaned.isEmpty) return '?';
    return cleaned.substring(0, 1).toUpperCase();
  }
}

class ItemTile extends StatelessWidget {
  final LearningItem item;
  final bool showTopic;
  const ItemTile(this.item, {super.key, this.showTopic = false});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final topic = context.watch<ContentRepository>().topic(item.topicId);
    final learned = state.progress[item.id];
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () => showItemDetail(context, item),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            ItemThumb(item),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.english, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 2),
                if (showTopic && topic != null)
                  Text(topic.title, style: TextStyle(color: topic.color, fontSize: 12, fontWeight: FontWeight.w600))
                else
                  KirikeniText(item),
              ]),
            ),
            if (learned != null)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Icon(learned.mastered ? Icons.verified_rounded : Icons.check_circle_outline_rounded,
                    size: 18, color: learned.mastered ? AppTheme.success : context.colors.outline),
              ),
            AudioButton(item.audio, size: 40),
          ]),
        ),
      ),
    );
  }
}

Future<void> showItemDetail(BuildContext context, LearningItem item) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => ItemDetailSheet(item: item),
    );

class ItemDetailSheet extends StatelessWidget {
  final LearningItem item;
  const ItemDetailSheet({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final topic = context.watch<ContentRepository>().topic(item.topicId);
    final fav = state.isFavourite(item.id);
    final p = state.progress[item.id];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: item.hasImage || item.sentences.isNotEmpty ? .75 : .5,
      minChildSize: .4,
      maxChildSize: .95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        children: [
          if (item.hasImage)
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: AspectRatio(aspectRatio: 4 / 3, child: MediaImage(item.image, fit: BoxFit.contain)),
            )
          else if (item.glyph != null)
            Center(child: Text(item.glyph!, style: const TextStyle(fontSize: 72, fontWeight: FontWeight.w800))),
          const SizedBox(height: 16),
          Row(children: [
            if (topic != null)
              Chip(
                label: Text(topic.title),
                avatar: Icon(Icons.folder_open_rounded, size: 16, color: topic.color),
                visualDensity: VisualDensity.compact,
              ),
            const Spacer(),
            IconButton(
              tooltip: fav ? 'Remove from favourites' : 'Add to favourites',
              onPressed: () => state.toggleFavourite(item.id),
              icon: Icon(fav ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: fav ? Colors.pink : null),
            ),
          ]),
          const SizedBox(height: 8),
          Text(item.english, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          KirikeniText(item, style: context.text.titleMedium?.copyWith(color: context.colors.secondary, fontWeight: FontWeight.w700)),
          if (item.note.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.info_outline_rounded, size: 18, color: context.colors.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(child: Text(item.note, style: TextStyle(color: context.colors.onSurfaceVariant))),
            ]),
          ],
          if (state.editorMode) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  showItemEditor(context, item);
                },
                icon: const Icon(Icons.edit_rounded),
                label: const Text('Edit this item'),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Row(children: [
            AudioButton(item.audio, size: 64, tooltip: 'Play'),
            const SizedBox(width: 16),
            AudioButton(item.audio, size: 48, rate: .7, icon: Icons.slow_motion_video_rounded, tooltip: 'Play slowly'),
            for (final alt in item.altAudio) ...[
              const SizedBox(width: 16),
              AudioButton(alt, size: 48, icon: Icons.record_voice_over_rounded, tooltip: 'Alternative recording'),
            ],
            const Spacer(),
            if (p != null)
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(p.mastered ? 'Mastered' : 'Learning', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('Level ${p.box} of ${ItemProgress.maxBox}', style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
              ]),
          ]),
          if (item.sentences.isNotEmpty) ...[
            const SizedBox(height: 28),
            Text('Example sentences', style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            for (var i = 0; i < item.sentences.length; i++)
              Card(
                color: context.colors.surfaceContainerHighest.withValues(alpha: .5),
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: AudioButton(item.sentences[i], size: 40),
                  title: Text(item.sentences.length == 1 ? 'Sentence using "${item.english}"' : 'Example ${i + 1}'),
                  subtitle: const Text('Native speaker recording'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
