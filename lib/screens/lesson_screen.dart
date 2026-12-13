import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/app_state.dart';
import '../data/content_repository.dart';
import '../models/content.dart';
import '../services/audio_service.dart';
import '../services/quiz_engine.dart';
import '../widgets/common.dart';
import '../widgets/item_widgets.dart';
import 'flows.dart';

/// Flashcard lesson: see the picture, hear the native recording, then move on.
/// Finishing the cards completes the lesson and offers a short quiz.
class LessonScreen extends StatefulWidget {
  final Lesson lesson;
  const LessonScreen({super.key, required this.lesson});
  @override
  State<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends State<LessonScreen> {
  late final List<LearningItem> _items = context.read<ContentRepository>().itemsFor(widget.lesson.itemIds);
  late final Topic _topic = context.read<ContentRepository>().topic(widget.lesson.topicId)!;
  final _pages = PageController();
  int _index = 0;
  bool _finished = false;
  int _xpEarned = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoplay());
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  AudioService get _audio => context.read<AudioService>();

  void _autoplay() {
    if (!mounted || _finished || !context.read<AppState>().autoplay) return;
    _audio.play(_items[_index].audio);
  }

  void _go(int delta) {
    final next = _index + delta;
    if (next < 0) return;
    if (next >= _items.length) {
      _finish();
      return;
    }
    _pages.animateToPage(next, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  void _finish() {
    final state = context.read<AppState>();
    final before = state.xp;
    state.completeLesson(widget.lesson.id, widget.lesson.itemIds);
    _audio.stop();
    _audio.effect('quiz_correct');
    setState(() {
      _finished = true;
      _xpEarned = state.xp - before;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (_, __) => _audio.stop(),
      child: Scaffold(
        appBar: AppBar(
          title: Text('${_topic.title} · ${widget.lesson.title}'),
          bottom: _finished
              ? null
              : PreferredSize(
                  preferredSize: const Size.fromHeight(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: (_index + 1) / _items.length),
                        duration: const Duration(milliseconds: 250),
                        builder: (_, v, __) => LinearProgressIndicator(
                          value: v,
                          minHeight: 8,
                          color: _topic.color,
                          backgroundColor: _topic.color.withValues(alpha: .15),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
        body: SafeArea(child: _finished ? _complete() : _cards()),
      ),
    );
  }

  Widget _cards() => Column(children: [
        Expanded(
          child: PageView.builder(
            controller: _pages,
            itemCount: _items.length,
            onPageChanged: (i) {
              setState(() => _index = i);
              _autoplay();
            },
            itemBuilder: (context, i) => _Flashcard(item: _items[i], topic: _topic),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Row(children: [
            IconButton.filledTonal(
              onPressed: _index == 0 ? null : () => _go(-1),
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: 'Previous',
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: () => _go(1),
                child: Text(_index + 1 >= _items.length ? 'Finish lesson' : 'Next  (${_index + 1}/${_items.length})'),
              ),
            ),
          ]),
        ),
      ]);

  Widget _complete() {
    final content = context.watch<ContentRepository>();
    final next = content.nextLesson(widget.lesson.id);
    return ListView(padding: const EdgeInsets.all(24), children: [
      const SizedBox(height: 24),
      const Center(child: Icon(Icons.celebration_rounded, size: 88, color: AppTheme.amber)),
      const SizedBox(height: 16),
      Text('Lesson complete!', textAlign: TextAlign.center, style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w900)),
      const SizedBox(height: 6),
      Text('You studied ${_items.length} words and earned $_xpEarned XP.',
          textAlign: TextAlign.center, style: TextStyle(color: context.colors.onSurfaceVariant)),
      const SizedBox(height: 28),
      FilledButton.icon(
        onPressed: () => openQuiz(context,
            title: '${_topic.title} · ${widget.lesson.title}',
            targets: _items,
            pool: content.topicItems(_topic.id),
            count: _items.length,
            difficulty: Difficulty.easy,
            replace: true),
        icon: const Icon(Icons.quiz_rounded),
        label: const Text('Check what you learned'),
      ),
      const SizedBox(height: 10),
      if (next != null) ...[
        Builder(builder: (context) {
          final locked = !context.watch<AppState>().canAccessLesson(next);
          return OutlinedButton.icon(
            onPressed: () {
              final nav = Navigator.of(context);
              nav.pop();
              openLesson(nav.context, next);
            },
            icon: Icon(locked ? Icons.lock_outline_rounded : Icons.skip_next_rounded),
            label: Text(
              locked
                  ? 'Unlock ${next.title}'
                  : next.topicId == _topic.id
                      ? 'Next lesson'
                      : 'Next: ${content.topic(next.topicId)!.title}',
            ),
          );
        }),
      ],
      const SizedBox(height: 10),
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
      const SizedBox(height: 24),
      Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
        for (final item in _items)
          ActionChip(
            avatar: const Icon(Icons.volume_up_rounded, size: 16),
            label: Text(item.glyph ?? item.english),
            onPressed: () => _audio.play(item.audio),
          ),
      ]),
    ]);
  }
}

class _Flashcard extends StatelessWidget {
  final LearningItem item;
  final Topic topic;
  const _Flashcard({required this.item, required this.topic});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final fav = state.isFavourite(item.id);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            Row(children: [
              Chip(label: Text(_typeLabel(item.type)), visualDensity: VisualDensity.compact),
              const Spacer(),
              IconButton(
                onPressed: () => state.toggleFavourite(item.id),
                icon: Icon(fav ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: fav ? Colors.pink : null),
                tooltip: 'Favourite',
              ),
            ]),
            const SizedBox(height: 8),
            if (item.hasImage)
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 260),
                  child: AspectRatio(aspectRatio: 4 / 3, child: MediaImage(item.image, fit: BoxFit.contain, fallbackColor: topic.color)),
                ),
              )
            else
              Container(
                height: 180,
                width: double.infinity,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: topic.color.withValues(alpha: .10), borderRadius: BorderRadius.circular(20)),
                padding: const EdgeInsets.all(16),
                child: Text(
                  item.glyph ?? item.english,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: item.glyph != null ? 72 : 28, fontWeight: FontWeight.w900, color: topic.color),
                ),
              ),
            const SizedBox(height: 20),
            Text(item.english, textAlign: TextAlign.center, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            KirikeniText(item, align: TextAlign.center),
            const SizedBox(height: 20),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              AudioButton(item.audio, size: 76, color: topic.color, tooltip: 'Play'),
              const SizedBox(width: 20),
              AudioButton(item.audio, size: 52, rate: .7, icon: Icons.slow_motion_video_rounded, color: topic.color, tooltip: 'Play slowly'),
              for (final alt in item.altAudio) ...[
                const SizedBox(width: 20),
                AudioButton(alt, size: 52, icon: Icons.record_voice_over_rounded, color: topic.color, tooltip: 'Alternative recording'),
              ],
            ]),
            if (item.sentences.isNotEmpty) ...[
              const SizedBox(height: 20),
              const Divider(),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Hear it in a sentence', style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (var i = 0; i < item.sentences.length; i++)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    AudioButton(item.sentences[i], size: 40, icon: Icons.chat_bubble_outline_rounded, color: topic.color),
                    const SizedBox(width: 6),
                    Text(item.sentences.length == 1 ? 'Example' : 'Example ${i + 1}'),
                  ]),
              ]),
            ],
          ]),
        ),
      ),
    );
  }

  static String _typeLabel(ItemType t) => switch (t) {
        ItemType.letter => 'Letter',
        ItemType.number => 'Number',
        ItemType.word => 'Word',
        ItemType.phrase => 'Phrase',
        ItemType.sentence => 'Sentence',
      };
}
