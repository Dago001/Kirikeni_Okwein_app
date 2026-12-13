import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../data/app_state.dart';
import '../services/sync_service.dart';

class BackupScreen extends StatelessWidget {
  const BackupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    return Scaffold(
      appBar: AppBar(title: const Text('Backup & sync')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        Text('Account sync', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (!sync.available)
          const _InfoCard(
            icon: Icons.cloud_off_rounded,
            text: 'Account sync is not switched on in this version of the app yet. '
                'You can still move your progress with a backup code below.',
          )
        else if (sync.signedIn)
          _SignedInCard(sync: sync)
        else
          const _SignInCard(),
        const SizedBox(height: 28),
        Text('Backup code', style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
          'Works without an account or internet. Copy the code, send it to yourself (for example on WhatsApp), '
          'then paste it on your other phone. Progress from both phones is combined; nothing is lost.',
          style: TextStyle(color: context.colors.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () => _copyCode(context),
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copy my code'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _restore(context),
              icon: const Icon(Icons.download_rounded),
              label: const Text('Restore'),
            ),
          ),
        ]),
      ]),
    );
  }

  Future<void> _copyCode(BuildContext context) async {
    final code = context.read<AppState>().exportBackup();
    await Clipboard.setData(ClipboardData(text: code));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Backup code copied. Paste it somewhere safe.')));
    }
  }

  Future<void> _restore(BuildContext context) async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore from a backup code'),
        content: TextField(
          controller: controller,
          minLines: 3,
          maxLines: 6,
          decoration: const InputDecoration(hintText: 'Paste the code that starts with KIRIKENI1:'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Restore')),
        ],
      ),
    );
    controller.dispose();
    if (code == null || !context.mounted) return;
    final ok = context.read<AppState>().importBackup(code);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok ? 'Progress restored and combined with this phone.' : 'That is not a valid backup code. Copy the whole code and try again.'),
    ));
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String text;
  const _InfoCard({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          contentPadding: const EdgeInsets.all(16),
          leading: Icon(icon, color: context.colors.primary),
          title: Text(text),
        ),
      );
}

class _SignedInCard extends StatelessWidget {
  final SyncService sync;
  const _SignedInCard({required this.sync});

  String _when(DateTime? t) {
    if (t == null) return 'Not synced yet';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'Synced just now';
    if (d.inHours < 1) return 'Synced ${d.inMinutes} min ago';
    return 'Synced at ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const CircleAvatar(backgroundColor: AppTheme.success, child: Icon(Icons.cloud_done_rounded, color: Colors.white)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(sync.user?.email ?? 'Signed in', style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text(sync.syncing ? 'Syncing…' : _when(sync.lastSynced), style: TextStyle(color: context.colors.onSurfaceVariant)),
                ]),
              ),
            ]),
            if (sync.error != null) ...[
              const SizedBox(height: 10),
              Text(sync.error!, style: const TextStyle(color: AppTheme.danger)),
            ],
            const SizedBox(height: 12),
            const Text('Your progress saves to your account automatically. Sign in with the same email on another phone to continue there.'),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: sync.syncing ? null : sync.syncNow,
                  icon: const Icon(Icons.sync_rounded),
                  label: const Text('Sync now'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: OutlinedButton(onPressed: sync.signOut, child: const Text('Sign out'))),
            ]),
          ]),
        ),
      );
}

class _SignInCard extends StatefulWidget {
  const _SignInCard();
  @override
  State<_SignInCard> createState() => _SignInCardState();
}

class _SignInCardState extends State<_SignInCard> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _newAccount = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final sync = context.read<SyncService>();
    setState(() {
      _busy = true;
      _message = null;
    });
    final error = _newAccount
        ? await sync.createAccount(_email.text, _password.text)
        : await sync.signIn(_email.text, _password.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = error;
    });
  }

  Future<void> _reset() async {
    if (_email.text.trim().isEmpty) {
      setState(() => _message = 'Enter your email first.');
      return;
    }
    final error = await context.read<SyncService>().resetPassword(_email.text);
    if (mounted) setState(() => _message = error ?? 'Password reset email sent. Check your inbox.');
  }

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
              _newAccount ? 'Create a free account to save your progress and use it on any phone.' : 'Sign in to sync your progress across phones.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(hintText: 'Email', prefixIcon: Icon(Icons.email_outlined)),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _password,
              obscureText: true,
              autofillHints: [_newAccount ? AutofillHints.newPassword : AutofillHints.password],
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(hintText: 'Password (6+ characters)', prefixIcon: Icon(Icons.lock_outline_rounded)),
            ),
            if (_message != null) ...[
              const SizedBox(height: 10),
              Text(_message!, style: TextStyle(color: _message!.startsWith('Password reset') ? AppTheme.success : AppTheme.danger)),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : Text(_newAccount ? 'Create account' : 'Sign in'),
            ),
            Row(children: [
              TextButton(
                onPressed: () => setState(() {
                  _newAccount = !_newAccount;
                  _message = null;
                }),
                child: Text(_newAccount ? 'I have an account' : 'Create an account'),
              ),
              const Spacer(),
              if (!_newAccount) TextButton(onPressed: _reset, child: const Text('Forgot password?')),
            ]),
          ]),
        ),
      );
}
