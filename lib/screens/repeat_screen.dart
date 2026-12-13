import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/app_state.dart';
import '../models/content.dart';
import '../services/audio_service.dart';
import '../services/cloud.dart';
import '../services/voice_recorder.dart';
import '../widgets/common.dart';
import '../widgets/item_widgets.dart';

enum _Phase { listen, speak, compare, yours, rate }

/// Speaking drill: hear the native speaker, say it aloud while the app records you,
/// then hear the native speaker and yourself back to back, and rate yourself.
/// Recording can be switched off; the drill then works as listen-pause-compare.
class RepeatScreen extends StatefulWidget {
  final String title;
  final List<LearningItem> items;
  const RepeatScreen({super.key, required this.title, required this.items});
  @override
  State<RepeatScreen> createState() => _RepeatScreenState();
}

class _RepeatScreenState extends State<RepeatScreen> {
  late final List<LearningItem> _queue = [...widget.items]..shuffle();
  final _recorder = VoiceRecorder();
  int _index = 0;
  _Phase _phase = _Phase.listen;
  int _run = 0;
  int _gotIt = 0;
  final Set<String> _practised = {};
  bool _done = false;
  bool _record = false;
  bool _recordingNow = false;
  String? _take;

  AudioService get _audio => context.read<AudioService>();
  LearningItem get _item => _queue[_index];

  /// Longer items get a longer turn.
  Duration get _speakTime =>
      _item.type == ItemType.phrase || _item.type == ItemType.sentence ? const Duration(seconds: 5) : const Duration(seconds: 3);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (context.read<AppState>().recordVoice) await _enableRecording(quiet: true);
      _start();
    });
  }

  Future<void> _enableRecording({bool quiet = false}) async {
    final ok = await _recorder.ensurePermission();
    if (!mounted) return;
    setState(() => _record = ok);
    if (!ok && !quiet) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Microphone access was refused. Allow it in your phone settings to record yourself.')),
      );
    }
  }

  Future<void> _toggleRecording() async {
    if (_record) {
      setState(() => _record = false);
    } else {
      await _enableRecording();
    }
    if (mounted) context.read<AppState>().setRecordVoice(_record);
  }

  Future<void> _start() async {
    final run = ++_run;
    setState(() {
      _phase = _Phase.listen;
      _take = null;
    });
    await _audio.play(_item.audio);
    if (!mounted || run != _run) return;

    setState(() => _phase = _Phase.speak);
    if (_record) _recordingNow = await _recorder.start();
    await Future.delayed(_speakTime);
    if (!mounted || run != _run) return;
    if (_recordingNow) {
      _take = await _recorder.stop();
      _recordingNow = false;
    }
    if (!mounted || run != _run) return;

    setState(() => _phase = _Phase.compare);
    await _audio.play(_item.audio);
    if (!mounted || run != _run) return;

    if (_take != null) {
      setState(() => _phase = _Phase.yours);
      await _audio.playRecording(_take!);
      if (!mounted || run != _run) return;
    }
    setState(() => _phase = _Phase.rate);
  }

  void _rate(bool gotIt) {
    _practised.add(_item.id);
    if (gotIt) {
      _gotIt++;
    } else if (_queue.length < widget.items.length * 2) {
      // Bring it back later in the session.
      _queue.add(_item);
    }
    if (_index + 1 >= _queue.length) {
      _finish();
      return;
    }
    setState(() => _index++);
    _start();
  }

  void _finish() {
    _run++;
    final state = context.read<AppState>();
    state.markLearned(_practised);
    state.addXp(_gotIt * 2);
    Cloud.log('repeat_complete', {'words': _practised.length, 'confident': _gotIt, 'recorded': _record ? 1 : 0});
    setState(() => _done = true);
  }

  @override
  void dispose() {
    _run++;
    if (_recordingNow) _recorder.stop();
    _recorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (_, __) => _audio.stop(),
      child: Scaffold(
        appBar: AppBar(
          title: Text('Listen & repeat · ${widget.title}'),
          actions: [
            if (!_done)
              IconButton(
                tooltip: _record ? 'Stop recording my voice' : 'Record my voice',
                onPressed: _toggleRecording,
                icon: Icon(_record ? Icons.mic_rounded : Icons.mic_off_rounded, color: _record ? AppTheme.danger : null),
              ),
          ],
        ),
        body: SafeArea(child: _done ? _summary() : _drill()),
      ),
    );
  }

  Widget _drill() {
    final item = _item;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: LinearProgressIndicator(value: _index / _queue.length, minHeight: 6, borderRadius: BorderRadius.circular(4)),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(20), children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(children: [
                ItemThumb(item, size: 160),
                const SizedBox(height: 16),
                Text(item.english, textAlign: TextAlign.center, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                KirikeniText(item, align: TextAlign.center),
              ]),
            ),
          ),
          const SizedBox(height: 28),
          _phaseView(),
        ]),
      ),
      if (_phase == _Phase.rate)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Row(children: [
            Expanded(
              child: OutlinedButton.icon(onPressed: () => _rate(false), icon: const Icon(Icons.replay_rounded), label: const Text('Again')),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(onPressed: () => _rate(true), icon: const Icon(Icons.thumb_up_rounded), label: const Text('Got it')),
            ),
          ]),
        )
      else
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: TextButton(onPressed: _start, child: const Text('Restart this word')),
        ),
    ]);
  }

  Widget _phaseView() {
    final (icon, title, subtitle) = switch (_phase) {
      _Phase.listen => (Icons.hearing_rounded, 'Listen carefully', 'A native speaker is saying the word.'),
      _Phase.speak => _record
          ? (Icons.mic_rounded, 'Your turn: say it aloud!', 'Recording you now. Copy the sounds and the tone.')
          : (Icons.record_voice_over_rounded, 'Your turn: say it aloud!', 'Copy the sounds and the tone.'),
      _Phase.compare => (Icons.hearing_rounded, 'Native speaker', 'Listen to the native speaker again…'),
      _Phase.yours => (Icons.person_rounded, 'Now you', '…and now your recording. Do they match?'),
      _Phase.rate => (Icons.rate_review_rounded, 'How did you do?', 'Be honest, you can repeat it later.'),
    };
    final color = _phase == _Phase.speak ? AppTheme.danger : context.colors.primary;
    return Column(children: [
      if (_phase == _Phase.speak)
        TweenAnimationBuilder<double>(
          key: ValueKey('speak$_index$_run'),
          tween: Tween(begin: 1, end: 0),
          duration: _speakTime,
          builder: (_, v, child) => ProgressRing(value: v, size: 96, color: color, child: child!),
          child: Icon(icon, size: 40, color: color),
        )
      else if (_phase == _Phase.rate)
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Column(children: [
            AudioButton(_item.audio, size: 72, tooltip: 'Native speaker'),
            const SizedBox(height: 6),
            const Text('Native', style: TextStyle(fontWeight: FontWeight.w700)),
          ]),
          if (_take != null) ...[
            const SizedBox(width: 32),
            Column(children: [
              AudioButton(_take!, size: 72, recording: true, icon: Icons.person_rounded, color: AppTheme.green, tooltip: 'My recording'),
              const SizedBox(height: 6),
              const Text('You', style: TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ],
        ])
      else
        CircleAvatar(radius: 48, backgroundColor: color.withValues(alpha: .12), child: Icon(icon, size: 40, color: color)),
      const SizedBox(height: 16),
      Text(title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: color)),
      const SizedBox(height: 4),
      Text(subtitle, textAlign: TextAlign.center, style: TextStyle(color: context.colors.onSurfaceVariant)),
      if (_phase == _Phase.rate && _take != null) ...[
        const SizedBox(height: 4),
        Text('Tap either button to compare again.', style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
      ],
    ]);
  }

  Widget _summary() => EmptyState(
        icon: Icons.record_voice_over_rounded,
        title: 'Great speaking practice!',
        message: 'You practised ${_practised.length} words and felt confident with $_gotIt. +${_gotIt * 2} XP',
        action: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
      );
}
