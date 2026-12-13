import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/app_state.dart';
import '../data/content_repository.dart';
import 'auth_screen.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  final _name = TextEditingController();
  int _page = 0;
  int _goal = 30;

  static const goals = [
    (10, 'Casual', '5 minutes a day'),
    (30, 'Regular', '10 minutes a day'),
    (50, 'Serious', '15 minutes a day'),
    (80, 'Intense', '20+ minutes a day'),
  ];

  @override
  void dispose() {
    _pages.dispose();
    _name.dispose();
    super.dispose();
  }

  void _next() {
    FocusScope.of(context).unfocus();
    if (_page < 2) {
      _pages.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
    } else {
      context.read<AppState>().completeOnboarding(name: _name.text, goal: _goal);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Row(children: [
              for (var i = 0; i < 3; i++)
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    height: 6,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      color: i <= _page ? context.colors.primary : context.colors.primary.withValues(alpha: .15),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
            ]),
          ),
          Expanded(
            child: PageView(
              controller: _pages,
              physics: const NeverScrollableScrollPhysics(),
              onPageChanged: (p) => setState(() => _page = p),
              children: [_welcome(), _nameStep(), _goalStep()],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                if (_page > 0)
                  TextButton(
                    onPressed: () => _pages.previousPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic),
                    child: const Text('Back'),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _next,
                    child: Text(_page == 0 ? 'Get started' : _page == 1 ? 'Continue' : 'Start learning'),
                  ),
                ),
              ]),
              if (_page == 0) ...[
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const AuthScreen(
                        completeOnboardingOnSuccess: true,
                        reason: 'Sign in with your email to restore your lessons, progress, and subscription on this device.',
                      ),
                    ),
                  ),
                  child: const Text('Already have an account? Sign in'),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _welcome() {
    final content = context.read<ContentRepository>();
    return ListView(padding: const EdgeInsets.all(24), children: [
      const SizedBox(height: 24),
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
        child: Image.asset('assets/images/logo_wakirike.png', height: 110, fit: BoxFit.contain),
      ),
      const SizedBox(height: 36),
      Text('Kirikeni Okwèin', style: context.text.displaySmall?.copyWith(fontWeight: FontWeight.w900, color: context.colors.primary)),
      const SizedBox(height: 8),
      Text('Learn to speak the Wakirike language, one word at a time.', style: context.text.titleMedium),
      const SizedBox(height: 28),
      _feature(Icons.record_voice_over_rounded, '${content.itemCount}+ native recordings', 'Every word and phrase spoken by Wakirike speakers.'),
      _feature(Icons.category_rounded, '${content.topics.length} topics', 'From the alphabet to proverbs, fish and family.'),
      _feature(Icons.psychology_rounded, 'Smart review', 'Quizzes and spaced repetition help words stick.'),
      _feature(Icons.wifi_off_rounded, 'Works offline', 'Everything is on your phone, no data needed.'),
    ]);
  }

  Widget _feature(IconData icon, String title, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(backgroundColor: context.colors.secondary.withValues(alpha: .12), child: Icon(icon, color: context.colors.secondary)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(text, style: TextStyle(color: context.colors.onSurfaceVariant)),
            ]),
          ),
        ]),
      );

  Widget _nameStep() => ListView(padding: const EdgeInsets.all(24), children: [
        const SizedBox(height: 40),
        Text('What should we call you?', style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text('Your name appears on your profile. You can skip this.', style: TextStyle(color: context.colors.onSurfaceVariant)),
        const SizedBox(height: 24),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => _next(),
          decoration: const InputDecoration(hintText: 'Your name', prefixIcon: Icon(Icons.person_outline_rounded)),
        ),
      ]);

  Widget _goalStep() => ListView(padding: const EdgeInsets.all(24), children: [
        const SizedBox(height: 40),
        Text('Pick a daily goal', style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text('Earn XP by finishing lessons and answering questions. You can change this later.',
            style: TextStyle(color: context.colors.onSurfaceVariant)),
        const SizedBox(height: 24),
        for (final g in goals)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: _goal == g.$1 ? context.colors.primary : Colors.transparent, width: 2),
              ),
              child: ListTile(
                onTap: () => setState(() => _goal = g.$1),
                contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                title: Text(g.$2, style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(g.$3),
                trailing: Text('${g.$1} XP', style: TextStyle(color: context.colors.primary, fontWeight: FontWeight.w800)),
                leading: Icon(_goal == g.$1 ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                    color: context.colors.primary),
              ),
            ),
          ),
      ]);
}
