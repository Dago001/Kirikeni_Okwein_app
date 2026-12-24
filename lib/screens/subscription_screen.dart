import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../core/subscription_config.dart';
import '../data/app_state.dart';
import '../models/content.dart';
import '../models/subscription.dart';
import '../services/subscription_service.dart';
import '../services/sync_service.dart';
import 'auth_screen.dart';
import 'legal_screen.dart';

/// Monthly & Annual subscription screen for `https://okwein.wakirike.org`,
/// Google Play, and Apple App Store.
class SubscriptionScreen extends StatefulWidget {
  final Lesson? lockedLesson;
  const SubscriptionScreen({super.key, this.lockedLesson});

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  SubscriptionPlan _selected = SubscriptionPlan.annual;
  WebPaymentGateway _gateway = WebPaymentGateway.credo;
  String? _statusMessage;

  String _priceFor(SubscriptionPlan plan) {
    const useNgn = kIsWeb;
    return switch (plan) {
      SubscriptionPlan.monthly => useNgn ? SubscriptionConfig.monthlyNgnLabel : SubscriptionConfig.monthlyUsdLabel,
      SubscriptionPlan.annual => useNgn ? SubscriptionConfig.annualNgnLabel : SubscriptionConfig.annualUsdLabel,
      SubscriptionPlan.free => 'Free',
    };
  }

  String _formatDate(DateTime dt) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  Future<void> _subscribe() async {
    final sync = context.read<SyncService>();
    final subs = context.read<SubscriptionService>();

    // Always link an account with a verified email before live payment so a lost phone never loses access.
    if (sync.available && !sync.signedIn) {
      final signedIn = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => const AuthScreen(
            startInCreateMode: true,
            requireVerifiedEmail: true,
            reason: 'Create an account and verify your email so your subscription stays linked to a real email across all devices.',
          ),
        ),
      );
      if (signedIn != true || !mounted) return;
      if (subs.isSubscribed) {
        Navigator.pop(context, true);
        return;
      }
    }

    if (sync.available && sync.signedIn && !sync.emailVerified) {
      final verified = await sync.checkEmailVerified();
      if (!mounted) return;
      if (!verified) {
        final err = await sync.sendEmailVerification();
        if (!mounted) return;
        setState(() {
          _statusMessage = err ??
              'Please verify ${sync.user?.email} first. We sent a verification link—check your Inbox and Spam/Junk folder, then tap "I\'ve verified".';
        });
        return;
      }
    }

    final error = kIsWeb
        ? await subs.startWebCheckout(plan: _selected, gateway: _gateway)
        : await subs.startMobilePurchase(_selected);
    if (!mounted) return;
    setState(() => _statusMessage = error);
  }

  Future<void> _restore() async {
    final sync = context.read<SyncService>();
    final subs = context.read<SubscriptionService>();
    if (sync.available && !sync.signedIn) {
      final ok = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => const AuthScreen(
            reason: 'Sign in with the email you used to subscribe so we can restore your plan and lessons.',
          ),
        ),
      );
      if (ok != true || !mounted) return;
    }
    final msg = await subs.restorePurchases();
    if (!mounted) return;
    setState(() => _statusMessage = msg);
    if (subs.isSubscribed && widget.lockedLesson != null) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final sync = context.watch<SyncService>();
    final subs = context.watch<SubscriptionService>();
    final sub = state.subscription;
    final hasActivePlan = (!sync.available || sync.signedIn) && state.isSubscribed;

    return Scaffold(
      appBar: AppBar(title: const Text('Kirikeni Plus')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
          if (hasActivePlan) ...[
            _ActivePlanCard(
              status: sub,
              email: sync.user?.email,
              expiresLabel: sub.expiresAt == null ? null : _formatDate(sub.expiresAt!),
              busy: subs.busy,
              onRefresh: () async {
                final ok = await subs.refreshStatus();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(ok ? 'Subscription status is up to date.' : 'No active cloud subscription found.'),
                ));
              },
              onClearSandbox: sub.isSandbox ? subs.clearSandboxPlan : null,
            ),
            const SizedBox(height: 16),
          ],
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(
                colors: [context.colors.primary, context.colors.secondary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(20)),
                child: const Text('FULL ACCESS', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11)),
              ),
              const SizedBox(height: 10),
              Text(
                widget.lockedLesson != null
                    ? 'Unlock ${widget.lockedLesson!.title} & all lessons'
                    : 'Learn the full Wakirike language',
                style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              const Text(
                'The introduction lesson is free for guests. Subscribe monthly (1 month) or annually (1 year) to unlock all 129 lessons across Web, Android, and iPhone.',
                style: TextStyle(color: Colors.white70),
              ),
            ]),
          ),
          const SizedBox(height: 18),
          _benefit(context, Icons.menu_book_rounded, 'All 29 topics & 129 lessons', 'Unlock every lesson beyond the free introduction.'),
          _benefit(context, Icons.devices_rounded, 'One account on every device', 'Continue seamlessly across language.wakirike.org, Android & iPhone.'),
          _benefit(context, Icons.wifi_off_rounded, 'Offline learning included', 'Study anywhere—your progress syncs automatically when online.'),
          _benefit(context, Icons.security_rounded, 'Safe if you lose your phone', 'Sign in with your email on a new device to restore everything.'),
          if (!hasActivePlan) ...[
            if (kIsWeb) ...[
              const SizedBox(height: 12),
              Text('Payment method on web', style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              SegmentedButton<WebPaymentGateway>(
                segments: const [
                  ButtonSegment(value: WebPaymentGateway.credo, label: Text('Credo (₦)')),
                  ButtonSegment(value: WebPaymentGateway.paystack, label: Text('Paystack (₦)')),
                  ButtonSegment(value: WebPaymentGateway.flutterwave, label: Text('Flutterwave (₦)')),
                ],
                selected: {_gateway},
                onSelectionChanged: (v) => setState(() {
                  _gateway = v.first;
                  _statusMessage = null;
                }),
              ),
            ],
            const SizedBox(height: 16),
            _PlanCard(
              title: 'Annual',
              price: _priceFor(SubscriptionPlan.annual),
              period: '/ year',
              subtitle: 'Best value · billed once a year',
              badge: SubscriptionConfig.annualSavingsBadge,
              selected: _selected == SubscriptionPlan.annual,
              onTap: () => setState(() => _selected = SubscriptionPlan.annual),
            ),
            const SizedBox(height: 10),
            _PlanCard(
              title: 'Monthly',
              price: _priceFor(SubscriptionPlan.monthly),
              period: '/ month',
              subtitle: 'Flexible · cancel anytime',
              selected: _selected == SubscriptionPlan.monthly,
              onTap: () => setState(() => _selected = SubscriptionPlan.monthly),
            ),
            if (sync.available && sync.signedIn && !sync.emailVerified) ...[
              const SizedBox(height: 12),
              Card(
                color: AppTheme.amber.withValues(alpha: .14),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Row(children: [
                      Icon(Icons.mark_email_unread_rounded, color: AppTheme.amber),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text('Email verification required', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    Text(
                      'Verify ${sync.user?.email} before subscribing so you can always recover your account and receive payment receipts. Check your Inbox and Spam/Junk folder.',
                      style: TextStyle(fontSize: 13, color: context.colors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton.tonal(
                        onPressed: subs.busy
                            ? null
                            : () async {
                                final ok = await sync.checkEmailVerified();
                                if (!mounted) return;
                                setState(() => _statusMessage = ok
                                    ? 'Email verified! You can now complete your subscription.'
                                    : 'Not verified yet—click the link in your email (check Spam/Junk) and try again.');
                              },
                        child: const Text("I've verified"),
                      ),
                      TextButton(
                        onPressed: subs.busy
                            ? null
                            : () async {
                                final err = await sync.sendEmailVerification();
                                if (!mounted) return;
                                setState(() => _statusMessage = err ?? 'Verification email sent! Check Inbox & Spam/Junk.');
                              },
                        child: const Text('Resend link'),
                      ),
                    ]),
                  ]),
                ),
              ),
            ],
            if (_statusMessage != null) ...[
              const SizedBox(height: 12),
              Text(_statusMessage!, style: TextStyle(color: context.colors.primary, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: subs.busy ? null : _subscribe,
              child: subs.busy
                  ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : Text(
                      sync.available && !sync.signedIn
                          ? 'Sign in & subscribe (${_priceFor(_selected)})'
                          : 'Subscribe · ${_priceFor(_selected)}',
                    ),
            ),
            const SizedBox(height: 10),
            Center(
              child: TextButton(
                onPressed: subs.busy ? null : _restore,
                child: const Text('Already subscribed? Restore purchases'),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            TextButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LegalScreen.terms())),
              child: const Text('Terms'),
            ),
            const Text('·'),
            TextButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LegalScreen.privacy())),
              child: const Text('Privacy'),
            ),
          ]),
        ]),
          ),
        ),
      ),
    );
  }

  Widget _benefit(BuildContext context, IconData icon, String title, String subtitle) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: context.colors.primary.withValues(alpha: .12),
            child: Icon(icon, size: 20, color: context.colors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(subtitle, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 13)),
            ]),
          ),
        ]),
      );
}

class _ActivePlanCard extends StatelessWidget {
  final SubscriptionStatus status;
  final String? email;
  final String? expiresLabel;
  final bool busy;
  final VoidCallback onRefresh;
  final VoidCallback? onClearSandbox;

  const _ActivePlanCard({
    required this.status,
    required this.email,
    required this.expiresLabel,
    required this.busy,
    required this.onRefresh,
    this.onClearSandbox,
  });

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const CircleAvatar(backgroundColor: AppTheme.success, child: Icon(Icons.verified_rounded, color: Colors.white)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${status.plan.label} active', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  Text(
                    '${status.providerLabel}${expiresLabel == null ? '' : ' · ${status.willRenew ? 'Renews' : 'Active until'} $expiresLabel'}',
                    style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 13),
                  ),
                ]),
              ),
            ]),
            if (email != null) ...[
              const SizedBox(height: 8),
              Text('Linked to $email', style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
            ],
            const SizedBox(height: 12),
            Wrap(spacing: 10, runSpacing: 8, children: [
              OutlinedButton.icon(
                onPressed: busy ? null : onRefresh,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Refresh status'),
              ),
              if (onClearSandbox != null)
                TextButton(
                  onPressed: onClearSandbox,
                  child: const Text('Switch back to Free (Preview)'),
                ),
            ]),
          ]),
        ),
      );
}

class _PlanCard extends StatelessWidget {
  final String title;
  final String price;
  final String period;
  final String subtitle;
  final String? badge;
  final bool selected;
  final VoidCallback onTap;

  const _PlanCard({
    required this.title,
    required this.price,
    required this.period,
    required this.subtitle,
    this.badge,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: selected ? context.colors.primary : context.colors.outlineVariant, width: selected ? 2.5 : 1),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Icon(
                selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                color: selected ? context.colors.primary : context.colors.outline,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                    if (badge != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: AppTheme.success.withValues(alpha: .16), borderRadius: BorderRadius.circular(12)),
                        child: Text(badge!, style: const TextStyle(color: AppTheme.success, fontWeight: FontWeight.w800, fontSize: 11)),
                      ),
                    ],
                  ]),
                  const SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
                ]),
              ),
              const SizedBox(width: 8),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(price, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: context.colors.primary)),
                Text(period, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12)),
              ]),
            ]),
          ),
        ),
      );
}
