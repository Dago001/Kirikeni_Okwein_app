import 'package:flutter/foundation.dart';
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
import 'services/remote_content_service.dart';
import 'services/subscription_service.dart';
import 'services/sync_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(prefs);
  await Cloud.init(shareUsage: state.shareUsage);
  final content = await ContentRepository.load();
  final remoteContent = RemoteContentService(content, prefs)..start();
  final editor = ContentEditor(content, prefs)..start();
  final sync = SyncService(state)..start();
  final subscriptions = SubscriptionService(state, sync)..start();
  final reminders = ReminderService();
  // Re-arm the reminder on each launch so it follows time-zone changes and app updates.
  if (state.reminderEnabled) reminders.schedule(state.reminderHour, state.reminderMinute).catchError((_) {});
  Cloud.log('app_open');
  runApp(KirikeniApp(
    state: state,
    content: content,
    audio: AudioService(),
    editor: editor,
    remoteContent: remoteContent,
    sync: sync,
    subscriptions: subscriptions,
    reminders: reminders,
  ));
}

class KirikeniApp extends StatefulWidget {
  final AppState state;
  final ContentRepository content;
  final AudioService audio;
  final ContentEditor? editor;
  final RemoteContentService? remoteContent;
  final SyncService? sync;
  final SubscriptionService? subscriptions;
  final ReminderService? reminders;
  const KirikeniApp({
    super.key,
    required this.state,
    required this.content,
    required this.audio,
    this.editor,
    this.remoteContent,
    this.sync,
    this.subscriptions,
    this.reminders,
  });

  @override
  State<KirikeniApp> createState() => _KirikeniAppState();
}

class _KirikeniAppState extends State<KirikeniApp> {
  // Tests and offline builds get working local-only services.
  late final ContentEditor _editor = widget.editor ?? ContentEditor(widget.content);
  late final RemoteContentService _remoteContent = widget.remoteContent ?? RemoteContentService(widget.content);
  late final SyncService _sync = widget.sync ?? SyncService(widget.state);
  late final SubscriptionService _subscriptions = widget.subscriptions ?? SubscriptionService(widget.state, _sync);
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
        ChangeNotifierProvider<RemoteContentService>.value(value: _remoteContent),
        ChangeNotifierProvider<SyncService>.value(value: _sync),
        ChangeNotifierProvider<SubscriptionService>.value(value: _subscriptions),
        Provider<ReminderService>.value(value: _reminders),
      ],
      child: Consumer<AppState>(
        builder: (context, state, _) => MaterialApp(
          title: 'Kirikeni Okwèin',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: state.themeMode,
          builder: (context, child) {
            if (!kIsWeb || child == null) return child ?? const SizedBox.shrink();
            return LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth <= 980) return child;
                return ColoredBox(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 980),
                      child: child,
                    ),
                  ),
                );
              },
            );
          },
          home: state.onboarded ? const ShellScreen() : const OnboardingScreen(),
        ),
      ),
    );
  }
}
