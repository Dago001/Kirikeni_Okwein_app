import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/app_theme.dart';
import 'data/app_state.dart';
import 'data/content_repository.dart';
import 'screens/onboarding_screen.dart';
import 'screens/shell_screen.dart';
import 'services/audio_service.dart';
import 'services/cloud.dart';
import 'services/content_editor.dart';
import 'services/reminder_service.dart';
import 'services/sync_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(prefs);
  await Cloud.init(shareUsage: state.shareUsage);
  final content = await ContentRepository.load();
  final editor = ContentEditor(content, prefs)..start();
  final sync = SyncService(state)..start();
  final reminders = ReminderService();
  // Re-arm the reminder on each launch so it follows time-zone changes and app updates.
  if (state.reminderEnabled) reminders.schedule(state.reminderHour, state.reminderMinute).catchError((_) {});
  Cloud.log('app_open');
  runApp(KirikeniApp(
    state: state,
    content: content,
    audio: AudioService(),
    editor: editor,
    sync: sync,
    reminders: reminders,
  ));
}

class KirikeniApp extends StatefulWidget {
  final AppState state;
  final ContentRepository content;
  final AudioService audio;
  final ContentEditor? editor;
  final SyncService? sync;
  final ReminderService? reminders;
  const KirikeniApp({
    super.key,
    required this.state,
    required this.content,
    required this.audio,
    this.editor,
    this.sync,
    this.reminders,
  });

  @override
  State<KirikeniApp> createState() => _KirikeniAppState();
}

class _KirikeniAppState extends State<KirikeniApp> {
  // Tests and offline builds get working local-only services.
  late final ContentEditor _editor = widget.editor ?? ContentEditor(widget.content);
  late final SyncService _sync = widget.sync ?? SyncService(widget.state);
  late final ReminderService _reminders = widget.reminders ?? ReminderService();

  @override
  void initState() {
    super.initState();
    widget.audio.sounds = widget.content.sounds;
    widget.state.addListener(_syncAudio);
    _syncAudio();
  }

  void _syncAudio() {
    widget.audio
      ..speed = widget.state.playbackSpeed
      ..effectsEnabled = widget.state.soundEffects;
  }

  @override
  void dispose() {
    widget.state.removeListener(_syncAudio);
    widget.audio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<ContentRepository>.value(value: widget.content),
        Provider<AudioService>.value(value: widget.audio),
        ChangeNotifierProvider<AppState>.value(value: widget.state),
        ChangeNotifierProvider<ContentEditor>.value(value: _editor),
        ChangeNotifierProvider<SyncService>.value(value: _sync),
        Provider<ReminderService>.value(value: _reminders),
      ],
      child: Consumer<AppState>(
        builder: (context, state, _) => MaterialApp(
          title: 'Kirikeni Okwèin',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: state.themeMode,
          home: state.onboarded ? const ShellScreen() : const OnboardingScreen(),
        ),
      ),
    );
  }
}
