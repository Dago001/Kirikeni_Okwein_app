import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/app_state.dart';
import '../services/subscription_service.dart';
import '../services/sync_service.dart';

/// Focused Sign-in / Create-account screen used for:
/// 1. Returning learners recovering their lessons & subscription on a new device.
/// 2. Linking an account right before checkout so subscriptions never stay device-locked.
class AuthScreen extends StatefulWidget {
  final bool startInCreateMode;
  final bool completeOnboardingOnSuccess;
  final bool requireVerifiedEmail;
  final String? reason;

  const AuthScreen({
    super.key,
    this.startInCreateMode = false,
    this.completeOnboardingOnSuccess = false,
    this.requireVerifiedEmail = false,
    this.reason,
  });

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  late bool _createMode = widget.startInCreateMode;
  bool _awaitingVerification = false;
  bool _busy = false;
  bool _obscure = true;
  String? _message;
  bool _isSuccessMessage = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() {
        _isSuccessMessage = false;
        _message = 'Enter your email and password.';
      });
      return;
    }

    final sync = context.read<SyncService>();

    setState(() {
      _busy = true;
      _message = null;
      _isSuccessMessage = false;
    });

    final error = _createMode
        ? await sync.createAccount(email, password)
        : await sync.signIn(email, password);

    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _message = error;
      });
      return;
    }

    // Strict rule: EVERY user (new or returning) must have a verified email before logging in.
    if (!sync.emailVerified) {
      String? sendErr;
      if (!_createMode) {
        sendErr = await sync.sendEmailVerification();
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _awaitingVerification = true;
        _isSuccessMessage = sendErr == null;
        _message = sendErr ??
            'Verification link sent to $email. Open your Inbox (and Spam/Junk), click the link, then tap "I\'ve verified my email".';
      });
      return;
    }

    await _finishSignIn();
  }

  Future<void> _finishSignIn() async {
    final sync = context.read<SyncService>();
    final subs = context.read<SubscriptionService>();
    final state = context.read<AppState>();
    // Pull cloud progress + verified subscription status immediately on sign-in.
    await Future.wait([sync.syncNow(), subs.refreshStatus()]);
    if (!mounted) return;
    if (widget.completeOnboardingOnSuccess && !state.onboarded) {
      state.completeOnboarding(name: state.learnerName, goal: state.dailyGoal);
    }
    Navigator.pop(context, true);
  }

  Future<void> _checkVerified() async {
    final sync = context.read<SyncService>();
    setState(() {
      _busy = true;
      _message = null;
    });
    final verified = await sync.checkEmailVerified();
    if (!mounted) return;
    if (verified) {
      await _finishSignIn();
      return;
    }
    setState(() {
      _busy = false;
      _isSuccessMessage = false;
      _message = 'Not verified yet. Open the verification email (check Spam/Junk too), click the link, then tap again.';
    });
  }

  Future<void> _resendVerification() async {
    final sync = context.read<SyncService>();
    setState(() {
      _busy = true;
      _message = null;
    });
    final err = await sync.sendEmailVerification();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _isSuccessMessage = err == null;
      _message = err ?? 'Verification email resent! Check your Inbox and Spam/Junk folder.';
    });
  }

  Future<void> _useDifferentEmail() async {
    setState(() => _busy = true);
    await context.read<SyncService>().signOut();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _awaitingVerification = false;
      _message = null;
    });
  }

  Future<void> _resetPassword() async {
    final email = _email.text.trim();
    if (email.isEmpty) {
      setState(() {
        _isSuccessMessage = false;
        _message = 'Enter your email first so we know where to send the reset link.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final error = await context.read<SyncService>().resetPassword(email);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _isSuccessMessage = error == null;
      _message = error ??
          'If an account exists for $email, a password reset link has been sent. Check your Inbox and Spam/Junk folder (or tap "Create a new account" if you haven\'t registered yet).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _awaitingVerification && sync.hasPendingUnverifiedUser) {
          // Never leave an unverified account signed in if the user backs out.
          sync.signOut();
        }
      },
      child: Scaffold(
      appBar: AppBar(title: Text(_awaitingVerification ? 'Verify email' : (_createMode ? 'Create account' : 'Sign in'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 32), children: [
          Text(
            _createMode ? 'Save your lessons & subscription' : 'Welcome back',
            style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          Text(
            widget.reason ??
                (_createMode
                    ? 'Create an account so your lessons, streaks, and subscription stay safe if you switch or lose your device.'
                    : 'Sign in with your email to restore your lessons, progress, and subscription on this device.'),
            style: TextStyle(color: context.colors.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          if (!sync.available)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(Icons.cloud_off_rounded, color: context.colors.primary),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text('Cloud accounts not connected yet', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Text(
                    'Connect Firebase (`flutterfire configure`) to enable email sign-in, automatic progress recovery, '
                    'and cross-device subscriptions across language.wakirike.org, Android, and iPhone.',
                    style: TextStyle(color: context.colors.onSurfaceVariant),
                  ),
                ]),
              ),
            )
          else if (_awaitingVerification)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    CircleAvatar(
                      backgroundColor: context.colors.primary.withValues(alpha: .14),
                      child: Icon(Icons.mark_email_unread_rounded, color: context.colors.primary),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text('Verify your email address', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Text(
                    'We sent a verification link to ${sync.user?.email ?? _email.text.trim()}.\n\n'
                    '1. Open your email Inbox (and check Spam / Junk).\n'
                    '2. Click the verification link from Kirikeni Okwèin.\n'
                    '3. Come back here and tap "I\'ve verified my email".',
                    style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.45),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _message!,
                      style: TextStyle(color: _isSuccessMessage ? AppTheme.success : AppTheme.danger, fontWeight: FontWeight.w600),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _busy ? null : _checkVerified,
                    icon: const Icon(Icons.verified_rounded),
                    label: _busy
                        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                        : const Text("I've verified my email"),
                  ),
                  const SizedBox(height: 8),
                  Wrap(alignment: WrapAlignment.spaceBetween, children: [
                    TextButton(
                      onPressed: _busy ? null : _resendVerification,
                      child: const Text('Resend verification email'),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _useDifferentEmail,
                      child: const Text('Use a different email'),
                    ),
                  ]),
                ]),
              ),
            )
          else
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _password,
                    obscureText: _obscure,
                    textInputAction: TextInputAction.done,
                    autofillHints: [_createMode ? AutofillHints.newPassword : AutofillHints.password],
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: _createMode ? 'Password (6+ characters)' : 'Password',
                      prefixIcon: const Icon(Icons.lock_outline_rounded),
                      suffixIcon: IconButton(
                        tooltip: _obscure ? 'Show password' : 'Hide password',
                        onPressed: () => setState(() => _obscure = !_obscure),
                        icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      ),
                    ),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _message!,
                      style: TextStyle(color: _isSuccessMessage ? AppTheme.success : AppTheme.danger, fontWeight: FontWeight.w600),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                        : Text(_createMode ? 'Create account & continue' : 'Sign in & restore progress'),
                  ),
                  const SizedBox(height: 8),
                  Wrap(alignment: WrapAlignment.spaceBetween, children: [
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                                _createMode = !_createMode;
                                _message = null;
                              }),
                      child: Text(_createMode ? 'I already have an account' : 'Create a new account'),
                    ),
                    if (!_createMode)
                      TextButton(
                        onPressed: _busy ? null : _resetPassword,
                        child: const Text('Forgot password?'),
                      ),
                  ]),
                ]),
              ),
            ),
        ]),
          ),
        ),
      ),
    ),
    );
  }
}
