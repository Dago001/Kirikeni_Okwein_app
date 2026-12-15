import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/achievements.dart';
import '../data/app_state.dart';
import '../services/sync_service.dart';
import '../widgets/common.dart';
import 'about_screen.dart';
import 'auth_screen.dart';
import 'favourites_screen.dart';
import 'settings_screen.dart';
import 'subscription_screen.dart';

class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key});

  /// Level n needs 50·n·(n+1)/2 XP in total: 50, 150, 300, 500…
  static (int level, double progress) levelFor(int xp) {
    var level = 1;
    var floor = 0;
    while (xp >= floor + 50 * level) {
      floor += 50 * level;
      level++;
    }
    return (level, (xp - floor) / (50 * level));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final sync = context.watch<SyncService>();
    final (level, levelProgress) = levelFor(s.xp);
    final unlocked = achievements.where((a) => a.unlocked(s)).length;

    return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 32), children: [
      Row(children: [
        Expanded(child: Text('Profile', style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w900))),
        IconButton(
          tooltip: 'Settings',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
        ),
      ]),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(children: [
            ProgressRing(
              value: levelProgress,
              size: 76,
              child: CircleAvatar(
                radius: 30,
                backgroundColor: context.colors.primaryContainer,
                child: Text(
                  s.learnerName.isEmpty ? '?' : s.learnerName.characters.first.toUpperCase(),
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: context.colors.onPrimaryContainer),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.learnerName.isEmpty ? 'Learner' : s.learnerName, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
                Text('Level $level · ${s.xp} XP', style: TextStyle(color: context.colors.primary, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text('${(levelProgress * 100).round()}% to level ${level + 1}', style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
              ]),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 2.3,
        children: [
          StatCard(label: 'Day streak', value: '${s.currentStreak}', icon: Icons.local_fire_department_rounded, color: Colors.orange),
          StatCard(label: 'Best streak', value: '${s.bestStreak}', icon: Icons.emoji_events_rounded, color: AppTheme.amber),
          StatCard(label: 'Words learned', value: '${s.learnedCount}', icon: Icons.school_rounded, color: AppTheme.green),
          StatCard(label: 'Mastered', value: '${s.masteredCount}', icon: Icons.verified_rounded, color: Colors.teal),
          StatCard(label: 'Lessons', value: '${s.completedLessons.length}', icon: Icons.task_alt_rounded),
          StatCard(label: 'Accuracy', value: s.answered == 0 ? '–' : '${(s.accuracy * 100).round()}%', icon: Icons.track_changes_rounded, color: Colors.pink),
        ],
      ),
      const SectionHeader('This week'),
      _WeekChart(values: s.weekXp, goal: s.dailyGoal),
      SectionHeader('Achievements · $unlocked/${achievements.length}'),
      for (final a in achievements) _AchievementTile(achievement: a, state: s),
      const SizedBox(height: 12),
      Card(
        child: Column(children: [
          ListTile(
            leading: Icon(
              s.isSubscribed ? Icons.workspace_premium_rounded : Icons.lock_open_rounded,
              color: s.isSubscribed ? AppTheme.success : context.colors.primary,
            ),
            title: Text(s.isSubscribed ? s.subscription.plan.label : 'Upgrade to Kirikeni Plus',
                style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(s.isSubscribed ? 'All 129 lessons unlocked' : 'Introduction lesson free · Subscribe to unlock all 29 topics'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SubscriptionScreen())),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.favorite_border_rounded),
            title: const Text('Favourites'),
            trailing: Text('${s.favourites.length}'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FavouritesScreen())),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('Settings'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.info_outline_rounded),
            title: const Text('About Kirikeni Okwèin'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AboutScreen())),
          ),
          if (sync.signedIn) ...[
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.logout_rounded, color: AppTheme.danger),
              title: const Text('Log out', style: TextStyle(color: AppTheme.danger, fontWeight: FontWeight.w800)),
              subtitle: sync.user?.email != null ? Text(sync.user!.email!) : null,
              onTap: () => _confirmLogout(context, sync),
            ),
          ] else if (sync.available) ...[
            const Divider(height: 1),
            ListTile(
              leading: Icon(Icons.login_rounded, color: context.colors.primary),
              title: const Text('Sign in / Create account', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: const Text('Save your progress and sync across devices'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AuthScreen())),
            ),
          ],
        ]),
      ),
    ]);
  }

  Future<void> _confirmLogout(BuildContext context, SyncService sync) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('Your progress and subscription stay linked to your account. You can sign back in anytime to continue.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await sync.signOut();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('You have been logged out.')));
      }
    }
  }
}

class _WeekChart extends StatelessWidget {
  final List<int> values;
  final int goal;
  const _WeekChart({required this.values, required this.goal});

  static const _days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final maxV = max(goal, values.fold<int>(0, max)).toDouble();
    final today = DateTime.now();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(children: [
          SizedBox(
            height: 120,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < values.length; i++)
                Expanded(
                  child: Tooltip(
                    message: '${values[i]} XP',
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      if (values[i] > 0)
                        Text('${values[i]}', style: TextStyle(fontSize: 10, color: context.colors.onSurfaceVariant)),
                      const SizedBox(height: 4),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 400),
                        width: 22,
                        height: maxV == 0 ? 4 : max(4, 90 * values[i] / maxV),
                        decoration: BoxDecoration(
                          color: values[i] >= goal ? AppTheme.success : context.colors.primary.withValues(alpha: values[i] > 0 ? .8 : .15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ]),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 8),
          Row(children: [
            for (var i = 0; i < values.length; i++)
              Expanded(
                child: Text(
                  _days[today.subtract(Duration(days: 6 - i)).weekday - 1],
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: i == 6 ? FontWeight.w900 : FontWeight.w500, color: context.colors.onSurfaceVariant),
                ),
              ),
          ]),
          const SizedBox(height: 6),
          Text('Green bars met your daily goal of $goal XP', style: TextStyle(fontSize: 12, color: context.colors.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

class _AchievementTile extends StatelessWidget {
  final Achievement achievement;
  final AppState state;
  const _AchievementTile({required this.achievement, required this.state});

  @override
  Widget build(BuildContext context) {
    final a = achievement;
    final done = a.unlocked(state);
    final c = done ? AppTheme.amber : context.colors.outline;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(backgroundColor: c.withValues(alpha: .15), child: Icon(a.icon, color: c)),
        title: Text(a.title, style: TextStyle(fontWeight: FontWeight.w800, color: done ? null : context.colors.onSurfaceVariant)),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(a.description),
          if (!done) ...[
            const SizedBox(height: 6),
            LinearProgressIndicator(value: a.current(state) / a.target, minHeight: 5, borderRadius: BorderRadius.circular(4)),
          ],
        ]),
        trailing: done ? const Icon(Icons.check_circle_rounded, color: AppTheme.success) : Text('${a.current(state)}/${a.target}'),
      ),
    );
  }
}
