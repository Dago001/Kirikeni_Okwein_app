import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/app_state.dart';
import '../services/cloud.dart';
import '../services/reminder_service.dart';
import 'about_screen.dart';
import 'backup_screen.dart';
import 'content_editor_screen.dart';
import 'subscription_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const goals = [10, 30, 50, 80];

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        _Section('Profile', [
          ListTile(
            leading: const Icon(Icons.person_outline_rounded),
            title: const Text('Name'),
            subtitle: Text(s.learnerName.isEmpty ? 'Not set' : s.learnerName),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _editName(context, s),
          ),
          ListTile(
            leading: const Icon(Icons.flag_outlined),
            title: const Text('Daily goal'),
            subtitle: Text('${s.dailyGoal} XP per day'),
            trailing: DropdownButton<int>(
              value: goals.contains(s.dailyGoal) ? s.dailyGoal : null,
              underline: const SizedBox(),
              items: [for (final g in goals) DropdownMenuItem(value: g, child: Text('$g XP'))],
              onChanged: (v) => v == null ? null : s.setDailyGoal(v),
            ),
          ),
        ]),
        _Section('Appearance', [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_outlined), label: Text('Light')),
                ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto_outlined), label: Text('Auto')),
                ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_outlined), label: Text('Dark')),
              ],
              selected: {s.themeMode},
              onSelectionChanged: (v) => s.setThemeMode(v.first),
            ),
          ),
        ]),
        _Section('Reminders', [
          _ReminderTiles(state: s),
        ]),
        _Section('Audio', [
          SwitchListTile(
            secondary: const Icon(Icons.play_circle_outline_rounded),
            title: const Text('Autoplay pronunciation'),
            subtitle: const Text('Play each word when a flashcard opens'),
            value: s.autoplay,
            onChanged: s.setAutoplay,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.music_note_outlined),
            title: const Text('Sound effects'),
            subtitle: const Text('Correct and wrong answer sounds'),
            value: s.soundEffects,
            onChanged: s.setSoundEffects,
          ),
          ListTile(
            leading: const Icon(Icons.speed_rounded),
            title: const Text('Playback speed'),
            subtitle: Slider(
              value: s.playbackSpeed,
              min: .5,
              max: 1.25,
              divisions: 3,
              label: '${s.playbackSpeed}×',
              onChanged: s.setPlaybackSpeed,
            ),
            trailing: Text('${s.playbackSpeed}×', style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.mic_none_rounded),
            title: const Text('Record my voice'),
            subtitle: const Text('In Listen & repeat, hear yourself after the native speaker'),
            value: s.recordVoice,
            onChanged: s.setRecordVoice,
          ),
        ]),
        _Section('Subscription', [
          ListTile(
            leading: Icon(
              s.isSubscribed ? Icons.workspace_premium_rounded : Icons.credit_card_rounded,
              color: s.isSubscribed ? AppTheme.success : context.colors.primary,
            ),
            title: Text(s.isSubscribed ? s.subscription.plan.label : 'Free plan'),
            subtitle: Text(s.isSubscribed ? 'Full access to all lessons' : 'Lesson 1 of every topic free · Upgrade monthly or annually'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SubscriptionScreen())),
          ),
        ]),
        _Section('Backup & sync', [
          ListTile(
            leading: const Icon(Icons.cloud_sync_outlined),
            title: const Text('Backup & sync'),
            subtitle: const Text('Keep your progress safe and use it on another phone'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BackupScreen())),
          ),
        ]),
        _Section('Privacy', [
          SwitchListTile(
            secondary: const Icon(Icons.insights_outlined),
            title: const Text('Share anonymous usage and crash reports'),
            subtitle: Text(Cloud.ready
                ? 'Helps the team fix problems and improve lessons. No names or recordings are sent.'
                : 'Not active in this version of the app.'),
            value: s.shareUsage,
            onChanged: (v) {
              s.setShareUsage(v);
              Cloud.setShareUsage(v);
            },
          ),
        ]),
        _Section('Content editing', [
          SwitchListTile(
            secondary: const Icon(Icons.edit_note_rounded),
            title: const Text('Editor mode'),
            subtitle: const Text('For native speakers helping to correct words and add spellings'),
            value: s.editorMode,
            onChanged: s.setEditorMode,
          ),
          if (s.editorMode)
            ListTile(
              leading: const Icon(Icons.spellcheck_rounded),
              title: const Text('Open content editor'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ContentEditorScreen())),
            ),
        ]),
        _Section('Data', [
          ListTile(
            leading: const Icon(Icons.restart_alt_rounded, color: AppTheme.danger),
            title: const Text('Reset progress', style: TextStyle(color: AppTheme.danger)),
            subtitle: const Text('Clears XP, streaks, lessons, reviews and favourites'),
            onTap: () => _confirmReset(context, s),
          ),
        ]),
        _Section('About', [
          ListTile(
            leading: const Icon(Icons.info_outline_rounded),
            title: const Text('About Kirikeni Okwèin'),
            subtitle: const Text('Version 2.0.0'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AboutScreen())),
          ),
        ]),
      ]),
    );
  }

  Future<void> _editName(BuildContext context, AppState s) async {
    final controller = TextEditingController(text: s.learnerName);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Your name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (name != null) s.setLearnerName(name);
  }

  Future<void> _confirmReset(BuildContext context, AppState s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset all progress?'),
        content: const Text('This permanently clears your XP, streaks, completed lessons, review schedule and favourites.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (ok == true) {
      s.resetProgress();
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Progress reset.')));
    }
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Section(this.title, this.children);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 8),
            child: Text(title.toUpperCase(),
                style: TextStyle(fontSize: 12, letterSpacing: 1, fontWeight: FontWeight.w800, color: context.colors.primary)),
          ),
          Card(child: Column(children: children)),
        ]),
      );
}

class _ReminderTiles extends StatelessWidget {
  final AppState state;
  const _ReminderTiles({required this.state});

  Future<void> _toggle(BuildContext context, bool on) async {
    final reminders = context.read<ReminderService>();
    if (on) {
      final allowed = await reminders.requestPermission();
      if (!allowed) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Notifications are blocked. Allow them for Kirikeni Okwèin in your phone settings.'),
          ));
        }
        return;
      }
      await reminders.schedule(state.reminderHour, state.reminderMinute);
    } else {
      await reminders.cancel();
    }
    state.setReminder(enabled: on);
  }

  Future<void> _pickTime(BuildContext context) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: state.reminderHour, minute: state.reminderMinute),
      helpText: 'Remind me every day at',
    );
    if (picked == null || !context.mounted) return;
    state.setReminder(enabled: state.reminderEnabled, hour: picked.hour, minute: picked.minute);
    if (state.reminderEnabled) await context.read<ReminderService>().schedule(picked.hour, picked.minute);
  }

  @override
  Widget build(BuildContext context) {
    final reminders = context.read<ReminderService>();
    if (!reminders.supported) {
      return const ListTile(
        leading: Icon(Icons.notifications_off_outlined),
        title: Text('Daily reminder'),
        subtitle: Text('Available in the Android and iPhone app'),
      );
    }
    final time = TimeOfDay(hour: state.reminderHour, minute: state.reminderMinute).format(context);
    return Column(children: [
      SwitchListTile(
        secondary: const Icon(Icons.notifications_active_outlined),
        title: const Text('Daily reminder'),
        subtitle: Text(state.reminderEnabled ? 'Every day at $time' : 'Off'),
        value: state.reminderEnabled,
        onChanged: (v) => _toggle(context, v),
      ),
      ListTile(
        enabled: state.reminderEnabled,
        leading: const Icon(Icons.schedule_rounded),
        title: const Text('Reminder time'),
        trailing: Text(time, style: const TextStyle(fontWeight: FontWeight.w700)),
        onTap: () => _pickTime(context),
      ),
    ]);
  }
}
