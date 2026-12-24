import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/subscription_config.dart';
import '../data/app_state.dart';
import 'cloud.dart';
import 'url_cleaner.dart';

/// Keeps progress in step across a learner's devices through their account.
///
/// Each account has one Firestore document, users/{uid}, holding the progress JSON.
/// Syncing downloads it, merges it into local progress (nothing is lost), and uploads
/// the result. Changes are uploaded a few seconds after the learner stops studying.
class SyncService extends ChangeNotifier {
  final AppState state;
  SyncService(this.state);

  User? user;
  bool syncing = false;
  DateTime? lastSynced;
  String? error;
  Timer? _debounce;
  bool _merging = false;
  bool _started = false;

  bool get available => Cloud.ready;

  /// Only accounts with a verified email count as signed in.
  /// Unverified accounts cannot log in, sync progress, or subscribe.
  bool get signedIn => user != null && (user!.emailVerified);
  bool get hasPendingUnverifiedUser => user != null && !user!.emailVerified;
  bool get emailVerified => user?.emailVerified ?? false;

  void start() {
    if (!available || _started) return;
    _started = true;
    FirebaseAuth.instance.authStateChanges().listen((u) {
      final changed = u?.uid != user?.uid;
      user = u;
      notifyListeners();
      if (u != null && changed && u.emailVerified) {
        _reportLearnerToBackend(u);
        syncNow();
      }
    });
    state.addListener(_onLocalChange);
  }

  void _onLocalChange() {
    if (!signedIn || _merging) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 8), syncNow);
  }

  DocumentReference<Map<String, dynamic>> get _doc =>
      FirebaseFirestore.instance.collection('users').doc(user!.uid);

  Future<void> syncNow() async {
    if (!signedIn || syncing) return;
    syncing = true;
    error = null;
    notifyListeners();
    try {
      final snap = await _doc.get();
      final remote = snap.data()?['state'];
      if (remote is String) {
        _merging = true;
        state.mergeProgress(jsonDecode(remote) as Map<String, dynamic>);
        _merging = false;
      }
      await _doc.set({
        'state': jsonEncode(state.progressJson()),
        'updatedAt': FieldValue.serverTimestamp(),
        'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      }, SetOptions(merge: true));
      _reportLearnerToBackend();
      lastSynced = DateTime.now();
    } catch (e, st) {
      _merging = false;
      error = 'Sync failed. Check your internet connection and try again.';
      Cloud.reportError(e, st, reason: 'progress sync');
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  Future<String?> signIn(String email, String password) =>
      _auth(() => FirebaseAuth.instance.signInWithEmailAndPassword(email: email.trim(), password: password), 'login');

  Future<String?> createAccount(String email, String password) async {
    final err = await _auth(
      () => FirebaseAuth.instance.createUserWithEmailAndPassword(email: email.trim(), password: password),
      'sign_up',
    );
    if (err != null) return err;
    await sendEmailVerification();
    return null;
  }

  Future<String?> sendEmailVerification() async {
    final u = user ?? (Cloud.ready ? FirebaseAuth.instance.currentUser : null);
    if (u == null) return 'Sign in first to verify your email.';
    if (u.emailVerified) return null;
    try {
      await u.sendEmailVerification(ActionCodeSettings(url: SubscriptionConfig.webOrigin));
      return null;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'too-many-requests') {
        return 'Verification email was just sent. Please wait a minute and check your Inbox and Spam/Junk folder.';
      }
      // Retry without ActionCodeSettings in case domain isn't allow-listed in a dev build.
      try {
        await u.sendEmailVerification();
        return null;
      } on FirebaseAuthException catch (e2) {
        return _message(e2);
      }
    } catch (_) {
      return 'Could not send verification email. Check your internet connection and try again.';
    }
  }

  /// Reloads the Firebase user profile from the server to check if they clicked the verification link.
  Future<bool> checkEmailVerified() async {
    final u = user ?? (Cloud.ready ? FirebaseAuth.instance.currentUser : null);
    if (u == null) return false;
    try {
      await u.reload();
      user = FirebaseAuth.instance.currentUser;
      notifyListeners();
      return user?.emailVerified ?? false;
    } catch (_) {
      return user?.emailVerified ?? false;
    }
  }

  Future<String?> resetPassword(String email) async {
    final trimmed = email.trim();
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(
        email: trimmed,
        actionCodeSettings: ActionCodeSettings(url: SubscriptionConfig.webOrigin),
      );
      return null;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'invalid-continue-uri' || e.code == 'unauthorized-continue-uri') {
        try {
          await FirebaseAuth.instance.sendPasswordResetEmail(email: trimmed);
          return null;
        } on FirebaseAuthException catch (e2) {
          return _message(e2);
        }
      }
      return _message(e);
    }
  }

  Future<void> signOut() async {
    _debounce?.cancel();
    if (signedIn && !syncing) {
      await syncNow().catchError((_) {});
    }
    await FirebaseAuth.instance.signOut();
    state.signOutLocalSession();
    clearCheckoutQueryParams();
  }

  /// Sends a lightweight learner registration/progress heartbeat to the CMS backend
  /// so admins can see total registered users and active learners in the dashboard.
  Future<void> _reportLearnerToBackend([User? target]) async {
    final api = SubscriptionConfig.effectiveContentApiUrl;
    final u = target ?? user;
    if (api.isEmpty || u == null) return;
    try {
      final base = api.replaceAll(RegExp(r'/$'), '');
      await http
          .post(
            Uri.parse('$base/api/learners/sync'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'uid': u.uid,
              'email': u.email ?? '',
              'name': state.learnerName.isNotEmpty ? state.learnerName : (u.displayName ?? ''),
              'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
              'xp': state.xp,
              'completedLessonsCount': state.completedLessons.length,
              'learnedWordsCount': state.learnedCount,
              'streak': state.currentStreak,
            }),
          )
          .timeout(const Duration(seconds: 6));
    } catch (e) {
      debugPrint('Learner backend sync skipped: $e');
    }
  }

  /// Returns null on success, or a message to show the learner.
  Future<String?> _auth(Future<UserCredential> Function() call, String event) async {
    try {
      final cred = await call();
      if (cred.user != null) {
        user = cred.user;
        if (cred.user!.emailVerified) {
          _reportLearnerToBackend(cred.user);
        }
      }
      Cloud.log(event);
      return null;
    } on FirebaseAuthException catch (e) {
      return _message(e);
    } catch (e) {
      return 'Something went wrong. Check your internet connection and try again.';
    }
  }

  static String _message(FirebaseAuthException e) => switch (e.code) {
        'invalid-email' => 'That email address does not look right.',
        'user-not-found' || 'wrong-password' || 'invalid-credential' => 'Email or password is incorrect.',
        'email-already-in-use' => 'An account with this email already exists. Sign in instead.',
        'weak-password' => 'Choose a password with at least 6 characters.',
        'too-many-requests' => 'Too many attempts. Wait a moment and try again.',
        'network-request-failed' => 'No internet connection.',
        _ => e.message ?? 'Sign-in failed.',
      };

  @override
  void dispose() {
    _debounce?.cancel();
    state.removeListener(_onLocalChange);
    super.dispose();
  }
}
