import 'package:flutter/material.dart';

import '../core/app_theme.dart';

/// Real, offline-capable Terms of Use and Privacy Policy screens for Kirikeni Okwèin 2.0.
class LegalScreen extends StatelessWidget {
  final String title;
  final String updated;
  final List<(String heading, String body)> sections;

  const LegalScreen._({
    required this.title,
    required this.updated,
    required this.sections,
  });

  factory LegalScreen.terms() => const LegalScreen._(
        title: 'Terms of Use',
        updated: 'Last updated: December 2026',
        sections: [
          (
            '1. About Kirikeni Okwèin',
            'Kirikeni Okwèin is a Wakirike (Okrika) language-learning application provided by the Wakirike Development Coalition. '
                'By using the web app (language.wakirike.org) or mobile apps (Android and iOS), you agree to these Terms of Use.',
          ),
          (
            '2. Free Access & Subscriptions',
            'Guests and free learners can take the Introduction lesson (Alphabet · Lesson 1) at no cost. '
                'Unlocking all 29 topics and 129 lessons requires an active Kirikeni Plus subscription:\n'
                '• Monthly plan: valid for 1 calendar month from the date your payment is captured.\n'
                '• Annual plan: valid for 1 calendar year from the date your payment is captured.\n'
                'When a plan expires, paid lessons lock until renewed, while all of your learning progress, XP, streaks, and favourites remain safely saved.',
          ),
          (
            '3. Payments & Billing',
            'Payments on the web are processed securely by Paystack or Flutterwave. Payments inside the Android or iOS mobile apps '
                'are processed by Google Play Billing or the Apple App Store. We never store your raw debit/credit card numbers. '
                'Subscriptions are linked to your signed-in account so you can continue learning across devices or recover access if you lose your phone.',
          ),
          (
            '4. Acceptable Use & Intellectual Property',
            'All native speaker recordings, example sentences, illustrations, lesson structures, and Wakirike Development Coalition branding '
                'are protected intellectual property. You may use the app for personal, family, and educational language learning. '
                'Redistributing, reselling, or scraping the audio recordings or curriculum without written permission is prohibited.',
          ),
          (
            '5. Account Responsibility',
            'You are responsible for keeping your account email and password confidential. You may sign out at any time from Profile → Log out.',
          ),
          (
            '6. Contact',
            'Questions about subscriptions, refunds, or these Terms can be sent to support@wakirike.org.',
          ),
        ],
      );

  factory LegalScreen.privacy() => const LegalScreen._(
        title: 'Privacy Policy',
        updated: 'Last updated: December 2026',
        sections: [
          (
            '1. Information We Collect',
            '• Account details: Your email address when you create an account, plus an optional learner display name.\n'
                '• Learning progress: Completed lessons, XP, streaks, spaced-repetition review state, and favourite words so your progress syncs across devices.\n'
                '• Subscription records: Verified plan type (Monthly/Annual), payment provider (Paystack, Flutterwave, Google Play, or App Store), payment reference, and expiry date.',
          ),
          (
            '2. Voice Recordings Stay on Your Device',
            'When you use the "Listen & repeat" pronunciation feature, your voice recordings are stored only temporarily on your own device '
                'and are never uploaded to our servers or shared with third parties.',
          ),
          (
            '3. Payment Security',
            'All card, bank transfer, and mobile payment details are handled directly by Paystack, Flutterwave, Google Play, or Apple. '
                'Kirikeni Okwèin never sees or stores your card numbers, CVV, or banking PINs.',
          ),
          (
            '4. Optional Analytics & Crash Reports',
            'We may collect anonymous crash reports and aggregate lesson statistics to fix bugs and improve the curriculum. '
                'No names, emails, or voice recordings are included, and you can opt out anytime under Settings → Privacy.',
          ),
          (
            '5. Data Control & Deletion',
            'You can clear your local learning progress anytime in Settings → Reset progress, sign out from Profile → Log out, '
                'or request permanent deletion of your cloud account and data by emailing support@wakirike.org.',
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
              children: [
                Text(updated, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 13)),
                const SizedBox(height: 16),
                for (final (heading, body) in sections)
                  Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(heading, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        Text(body, style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.5)),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
