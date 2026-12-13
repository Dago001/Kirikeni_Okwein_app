import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../data/app_state.dart';
import 'cloud.dart';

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
  bool get signedIn => user != null;

  void start() {
    if (!available || _started) return;
    _started = true;
    FirebaseAuth.instance.authStateChanges().listen((u) {
      final changed = u?.uid != user?.uid;
      user = u;
      notifyListeners();
      if (u != null && changed) syncNow();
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
      });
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

  Future<String?> createAccount(String email, String password) =>
      _auth(() => FirebaseAuth.instance.createUserWithEmailAndPassword(email: email.trim(), password: password), 'sign_up');

  Future<String?> resetPassword(String email) async {
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim());
      return null;
    } on FirebaseAuthException catch (e) {
      return _message(e);
    }
  }

  Future<void> signOut() async {
    _debounce?.cancel();
    await FirebaseAuth.instance.signOut();
  }

  /// Returns null on success, or a message to show the learner.
  Future<String?> _auth(Future<UserCredential> Function() call, String event) async {
    try {
      await call();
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
