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

  void _openSignIn() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const AuthScreen(
          completeOnboardingOnSuccess: true,
          reason: 'Sign in with your email to restore your lessons, progress, and subscription on this device.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= 840;
            final showBottomBar = !(isDesktop && _page == 0);
            final maxStepWidth = isDesktop && _page == 0 ? 980.0 : 540.0;

            return Column(children: [
              Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxStepWidth),
                  child: Padding(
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
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _pages,
                  physics: const NeverScrollableScrollPhysics(),
                  onPageChanged: (p) => setState(() => _page = p),
                  children: [
                    isDesktop ? _welcomeDesktop() : _welcomeMobile(),
                    _centeredStep(_nameStep()),
                    _centeredStep(_goalStep()),
                  ],
                ),
              ),
              if (showBottomBar)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 540),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Row(children: [
                          if (_page > 0) ...[
                            TextButton(
                              onPressed: () => _pages.previousPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic),
                              child: const Text('Back'),
                            ),
                            const SizedBox(width: 12),
                          ],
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
                            onPressed: _openSignIn,
                            child: const Text('Already have an account? Sign in'),
                          ),
                        ],
                      ]),
                    ),
                  ),
                ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _centeredStep(Widget child) => Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 540), child: child),
      );

  /// Desktop 2-column hero welcome screen (preserves mobile layout below 840px).
  Widget _welcomeDesktop() {
    final content = context.read<ContentRepository>();
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              flex: 5,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                  child: Image.asset('assets/images/logo_wakirike.png', height: 78, fit: BoxFit.contain),
                ),
                const SizedBox(height: 28),
                Text(
                  'Kirikeni Okwèin',
                  style: context.text.displayMedium?.copyWith(fontWeight: FontWeight.w900, color: context.colors.primary),
                ),
                const SizedBox(height: 10),
                Text(
                  'Learn to speak the Wakirike language, one word at a time.',
                  style: context.text.titleLarge?.copyWith(color: context.colors.onSurfaceVariant, height: 1.35),
                ),
                const SizedBox(height: 32),
                Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(200, 52), padding: const EdgeInsets.symmetric(horizontal: 28)),
                    onPressed: _next,
                    child: const Text('Get started'),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(200, 52), padding: const EdgeInsets.symmetric(horizontal: 24)),
                    onPressed: _openSignIn,
                    child: const Text('Already have an account? Sign in'),
                  ),
                ]),
              ]),
            ),
            const SizedBox(width: 48),
            Expanded(
              flex: 5,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    _feature(Icons.record_voice_over_rounded, '${content.itemCount}+ native recordings', 'Every word and phrase spoken by Wakirike speakers.'),
                    _feature(Icons.category_rounded, '${content.topics.length} topics', 'From the alphabet to proverbs, fish and family.'),
                    _feature(Icons.psychology_rounded, 'Smart review', 'Quizzes and spaced repetition help words stick.'),
                    _feature(Icons.wifi_off_rounded, 'Works offline', 'Learn anytime across web, Android, and iPhone—even without data.', bottomPadding: 0),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  /// Original mobile welcome view (unchanged structure, clean bottom spacing).
  Widget _welcomeMobile() {
    final content = context.read<ContentRepository>();
    return ListView(padding: const EdgeInsets.fromLTRB(24, 24, 24, 16), children: [
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
        child: Image.asset('assets/images/logo_wakirike.png', height: 110, fit: BoxFit.contain),
      ),
      const SizedBox(height: 32),
      Text('Kirikeni Okwèin', style: context.text.displaySmall?.copyWith(fontWeight: FontWeight.w900, color: context.colors.primary)),
      const SizedBox(height: 8),
      Text('Learn to speak the Wakirike language, one word at a time.', style: context.text.titleMedium),
      const SizedBox(height: 24),
      _feature(Icons.record_voice_over_rounded, '${content.itemCount}+ native recordings', 'Every word and phrase spoken by Wakirike speakers.'),
      _feature(Icons.category_rounded, '${content.topics.length} topics', 'From the alphabet to proverbs, fish and family.'),
      _feature(Icons.psychology_rounded, 'Smart review', 'Quizzes and spaced repetition help words stick.'),
      _feature(Icons.wifi_off_rounded, 'Works offline', 'Everything is on your device, no data needed.', bottomPadding: 4),
    ]);
  }

  Widget _feature(IconData icon, String title, String text, {double bottomPadding = 16}) => Padding(
        padding: EdgeInsets.only(bottom: bottomPadding),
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
