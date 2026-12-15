import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/app_state.dart';
import '../models/content.dart';
import '../services/audio_service.dart';
import '../services/quiz_engine.dart';
import '../widgets/common.dart';
import '../widgets/item_widgets.dart';
import 'flows.dart';

class QuizScreen extends StatefulWidget {
  final String title;
  final List<QuizQuestion> questions;
  final bool dailyChallenge;
  const QuizScreen({super.key, required this.title, required this.questions, this.dailyChallenge = false});

  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> {
  int _index = 0;
  LearningItem? _selected;
  bool _checked = false;
  bool _finished = false;
  final List<LearningItem> _missed = [];
  int _correct = 0;
  late final int _xpAtStart;

  QuizQuestion get _q => widget.questions[_index];
  AudioService get _audio => context.read<AudioService>();

  @override
  void initState() {
    super.initState();
    _xpAtStart = context.read<AppState>().xp;
    WidgetsBinding.instance.addPostFrameCallback((_) => _playPrompt());
  }

  void _playPrompt() {
    if (!mounted || _finished) return;
    if (_q.kind != QuestionKind.meaningPickAudio) _audio.play(_q.answer.audio);
  }

  void _select(LearningItem option) {
    if (_checked) return;
    setState(() => _selected = option);
    if (_q.kind == QuestionKind.meaningPickAudio) _audio.play(option.audio);
  }

  void _check() {
    final right = _selected?.id == _q.answer.id;
    context.read<AppState>().recordAnswer(_q.answer.id, right);
    _audio.effect(right ? 'quiz_correct' : 'quiz_wrong');
    setState(() {
      _checked = true;
      if (right) {
        _correct++;
      } else {
        _missed.add(_q.answer);
      }
    });
  }

  void _next() {
    if (_index + 1 >= widget.questions.length) {
      context.read<AppState>().finishQuiz(correct: _correct, total: widget.questions.length, dailyChallenge: widget.dailyChallenge);
      _audio.stop();
      setState(() => _finished = true);
      return;
    }
    setState(() {
      _index++;
      _selected = null;
      _checked = false;
    });
    _playPrompt();
  }

  Future<bool> _confirmExit() async {
    if (_finished || _index == 0 && !_checked) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave the quiz?'),
        content: const Text('Your answers so far are saved, but you will not finish this quiz.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep going')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Leave')),
        ],
      ),
    );
    return leave ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmExit() && context.mounted) {
          _audio.stop();
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.maybePop(context)),
          bottom: _finished
              ? null
              : PreferredSize(
                  preferredSize: const Size.fromHeight(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: (_index + (_checked ? 1 : 0)) / widget.questions.length,
                        minHeight: 8,
                      ),
                    ),
                  ),
                ),
        ),
        body: SafeArea(child: _finished ? _results() : _question()),
      ),
    );
  }

  // ---- Question -------------------------------------------------------

  Widget _question() {
    final q = _q;
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 16), children: [
          Text('Question ${_index + 1} of ${widget.questions.length}', style: TextStyle(color: context.colors.onSurfaceVariant)),
          const SizedBox(height: 6),
          Text(_prompt(q), style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 20),
          if (q.kind == QuestionKind.meaningPickAudio) _meaningPrompt(q.answer) else _listenPrompt(q.answer),
          const SizedBox(height: 24),
          switch (q.kind) {
            QuestionKind.listenPickImage => _imageOptions(q),
            QuestionKind.listenPickMeaning => _textOptions(q),
            QuestionKind.meaningPickAudio => _audioOptions(q),
          },
        ]),
      ),
      _footer(),
    ]);
  }

  String _prompt(QuizQuestion q) => switch (q.kind) {
        QuestionKind.listenPickImage => 'Listen and choose the picture',
        QuestionKind.listenPickMeaning => switch (q.answer.type) {
            ItemType.letter => 'Which letter is this?',
            ItemType.number => 'Which number is this?',
            _ => 'What does this mean?',
          },
        QuestionKind.meaningPickAudio => 'Which recording says this?',
      };

  Widget _listenPrompt(LearningItem answer) => Center(
        child: Column(children: [
          AudioButton(answer.audio, size: 96, tooltip: 'Play again'),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: () => _audio.play(answer.audio, rate: .7),
            icon: const Icon(Icons.slow_motion_video_rounded),
            label: const Text('Play slowly'),
          ),
        ]),
      );

  Widget _meaningPrompt(LearningItem answer) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            ItemThumb(answer, size: 72),
            const SizedBox(width: 16),
            Expanded(child: Text(answer.english, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w900))),
          ]),
        ),
      );

  Color? _optionColor(LearningItem o) {
    if (!_checked) return _selected?.id == o.id ? context.colors.primary : null;
    if (o.id == _q.answer.id) return AppTheme.success;
    if (o.id == _selected?.id) return AppTheme.danger;
    return null;
  }

  ShapeBorder _optionShape(LearningItem o) {
    final c = _optionColor(o);
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: c ?? context.colors.outlineVariant, width: c == null ? 1 : 3),
    );
  }

  Widget _imageOptions(QuizQuestion q) => GridView.count(
        crossAxisCount: q.options.length > 4 ? 3 : 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        children: [
          for (final o in q.options)
            Card(
              shape: _optionShape(o),
              child: InkWell(
                onTap: () => _select(o),
                child: Stack(fit: StackFit.expand, children: [
                  Padding(padding: const EdgeInsets.all(6), child: ClipRRect(borderRadius: BorderRadius.circular(12), child: MediaImage(o.image))),
                  if (_checked && (o.id == q.answer.id || o.id == _selected?.id))
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        color: _optionColor(o)!.withValues(alpha: .9),
                        padding: const EdgeInsets.all(4),
                        child: Text(o.english, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      ),
                    ),
                ]),
              ),
            ),
        ],
      );

  Widget _textOptions(QuizQuestion q) => Column(children: [
        for (final o in q.options)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              shape: _optionShape(o),
              child: ListTile(
                onTap: () => _select(o),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                title: Text(o.glyph ?? o.english, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                trailing: _checked && o.id == q.answer.id
                    ? const Icon(Icons.check_circle_rounded, color: AppTheme.success)
                    : _checked && o.id == _selected?.id
                        ? const Icon(Icons.cancel_rounded, color: AppTheme.danger)
                        : null,
              ),
            ),
          ),
      ]);

  Widget _audioOptions(QuizQuestion q) => Column(children: [
        for (var i = 0; i < q.options.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              shape: _optionShape(q.options[i]),
              child: ListTile(
                onTap: () => _select(q.options[i]),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                leading: IgnorePointer(child: AudioButton(q.options[i].audio, size: 44)),
                title: Text(_checked ? q.options[i].english : 'Recording ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: _checked ? null : const Text('Tap to listen and select'),
              ),
            ),
          ),
      ]);

  Widget _footer() {
    final right = _checked && _selected?.id == _q.answer.id;
    final bg = !_checked
        ? Colors.transparent
        : (right ? AppTheme.success : AppTheme.danger).withValues(alpha: .12);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      color: bg,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_checked) ...[
          Row(children: [
            Icon(right ? Icons.check_circle_rounded : Icons.error_rounded, color: right ? AppTheme.success : AppTheme.danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                right ? 'Correct!' : 'The answer is "${_q.answer.glyph ?? _q.answer.english}"',
                style: TextStyle(fontWeight: FontWeight.w800, color: right ? AppTheme.success : AppTheme.danger),
              ),
            ),
            AudioButton(_q.answer.audio, size: 36),
          ]),
          const SizedBox(height: 12),
        ],
        FilledButton(
          style: _checked
              ? FilledButton.styleFrom(
                  backgroundColor: right ? AppTheme.success : AppTheme.danger,
                  foregroundColor: Colors.white,
                )
              : null,
          onPressed: _selected == null ? null : (_checked ? _next : _check),
          child: Text(_checked ? (_index + 1 >= widget.questions.length ? 'See results' : 'Continue') : 'Check'),
        ),
      ]),
    );
  }

  // ---- Results --------------------------------------------------------

  Widget _results() {
    final total = widget.questions.length;
    final score = total == 0 ? 0.0 : _correct / total;
    final xp = context.read<AppState>().xp - _xpAtStart;
    final message = score == 1
        ? 'Perfect score!'
        : score >= .8
            ? 'Excellent work!'
            : score >= .5
                ? 'Good effort, keep practising.'
                : 'Keep going, practice makes perfect.';
    return ListView(padding: const EdgeInsets.all(24), children: [
      const SizedBox(height: 12),
      Center(
        child: ProgressRing(
          value: score,
          size: 140,
          stroke: 12,
          color: score >= .5 ? AppTheme.success : AppTheme.amber,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${(score * 100).round()}%', style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900)),
            Text('$_correct of $total', style: TextStyle(color: context.colors.onSurfaceVariant)),
          ]),
        ),
      ),
      const SizedBox(height: 20),
      Text(message, textAlign: TextAlign.center, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
      const SizedBox(height: 6),
      Text('+$xp XP${widget.dailyChallenge ? ' (including daily bonus)' : ''}',
          textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.amber, fontWeight: FontWeight.w800, fontSize: 16)),
      const SizedBox(height: 24),
      if (_missed.isNotEmpty) ...[
        FilledButton.icon(
          onPressed: () => openQuiz(context, title: 'Practise mistakes', targets: _missed, count: _missed.length, replace: true),
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Practise my mistakes'),
        ),
        const SizedBox(height: 10),
      ],
      OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
      if (_missed.isNotEmpty) ...[
        const SectionHeader('Words to review'),
        for (final item in _missed) ItemTile(item, showTopic: true),
      ],
    ]);
  }
}
