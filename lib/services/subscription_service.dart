import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../core/subscription_config.dart';
import '../data/app_state.dart';
import '../models/subscription.dart';
import 'cloud.dart';
import 'sync_service.dart';
import 'url_cleaner.dart';

enum WebPaymentGateway {
  paystack,
  flutterwave;

  String get label => switch (this) {
        WebPaymentGateway.paystack => 'Paystack (₦)',
        WebPaymentGateway.flutterwave => 'Flutterwave (₦)',
      };
}

/// Manages Monthly and Annual subscription entitlements across Web (`okwein.wakirike.org`),
/// Google Play, and Apple App Store.
///
/// Entitlements are verified server-side via webhooks (Paystack, Stripe, RevenueCat)
/// and stored in Firestore at `users/{uid}/subscription/current`. This service listens
/// to that document in real time while signed in and caches the result in [AppState]
/// so paid learners can continue studying offline.
class SubscriptionService extends ChangeNotifier {
  final AppState state;
  final SyncService sync;

  SubscriptionService(this.state, this.sync);

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _sub;
  String? _listeningUid;
  bool _started = false;
  bool busy = false;
  String? error;

  bool get isWeb => kIsWeb;
  bool get isSubscribed => state.isSubscribed;
  SubscriptionStatus get status => state.subscription;

  /// True when live cloud billing endpoints or store keys are configured.
  bool get liveBillingReady =>
      Cloud.ready && (kIsWeb ? SubscriptionConfig.hasWebBilling : SubscriptionConfig.hasMobileBilling);

  void start() {
    if (_started) return;
    _started = true;
    sync.addListener(_onAuthChanged);
    _initAuthAndReturn();
  }

  /// Waits for Firebase Auth to restore any existing session on launch before
  /// enforcing guest-free state or verifying a Paystack/Flutterwave redirect.
  Future<void> _initAuthAndReturn() async {
    User? current;
    if (Cloud.ready) {
      try {
        current = await FirebaseAuth.instance.authStateChanges().first.timeout(const Duration(seconds: 5));
      } catch (_) {
        current = FirebaseAuth.instance.currentUser;
      }
      if (current == null) {
        state.setActiveAccountUid(null);
        state.setSubscription(SubscriptionStatus.free);
        notifyListeners();
      } else {
        state.setActiveAccountUid(current.uid);
      }
    }
    _onAuthChanged();
    if (kIsWeb) {
      await _verifyCheckoutReturn(current ?? sync.user);
    }
  }

  /// Automatically verifies a Paystack or Flutterwave payment when the gateway
  /// redirects back to the web app after checkout (only for a signed-in user).
  Future<void> _verifyCheckoutReturn([User? signedInUser]) async {
    final params = Uri.base.queryParameters;
    final flwTxId = params['transaction_id'];
    final flwStatus = params['status'];
    final paystackRef = params['reference'] ?? params['trxref'];

    Uri? verifyUri;
    String? provider;
    if (flwTxId != null && flwTxId.trim().isNotEmpty && (flwStatus == null || flwStatus == 'successful' || flwStatus == 'completed')) {
      verifyUri = Uri.parse('${Uri.base.origin}/.netlify/functions/flutterwave-verify')
          .replace(queryParameters: {'transaction_id': flwTxId.trim()});
      provider = 'flutterwave';
    } else if (paystackRef != null && paystackRef.trim().isNotEmpty) {
      verifyUri = Uri.parse('${Uri.base.origin}/.netlify/functions/paystack-verify')
          .replace(queryParameters: {'reference': paystackRef.trim()});
      provider = 'paystack';
    }
    if (verifyUri == null) return;

    // Never grant a subscription to a logged-out guest from a stale URL parameter.
    final activeUser = signedInUser ?? sync.user ?? (Cloud.ready ? FirebaseAuth.instance.currentUser : null);
    if (Cloud.ready && activeUser == null) {
      clearCheckoutQueryParams();
      return;
    }

    try {
      final res = await http.get(verifyUri).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (data['verified'] == true) {
        final owner = activeUser?.uid ?? '';
        // Only unlock if the payment belongs to the signed-in user (by UID or email).
        final txUid = (data['uid'] as String? ?? '').trim();
        final txEmail = (data['email'] as String? ?? '').trim().toLowerCase();
        final userEmail = (activeUser?.email ?? '').trim().toLowerCase();
        final matchesUser = activeUser == null ||
            (txUid.isNotEmpty && txUid == owner) ||
            (txEmail.isNotEmpty && txEmail == userEmail);
        if (matchesUser) {
          state.setActiveAccountUid(owner);
          state.setSubscription(SubscriptionStatus.fromJson(data).forOwner(owner));
          Cloud.log('${provider}_verified', {'plan': data['plan'] ?? 'annual'});
          notifyListeners();
        }
      }
      clearCheckoutQueryParams();
    } catch (e) {
      debugPrint('$provider return verification skipped: $e');
    }
  }

  void _onAuthChanged() {
    if (!Cloud.ready) return;
    final user = sync.user ?? FirebaseAuth.instance.currentUser;
    final uid = user?.uid;

    if (uid == null) {
      _sub?.cancel();
      _sub = null;
      _listeningUid = null;
      state.setActiveAccountUid(null);
      state.setSubscription(SubscriptionStatus.free);
      notifyListeners();
      return;
    }

    if (uid == _listeningUid) return;
    _sub?.cancel();
    _sub = null;
    _listeningUid = uid;
    state.setActiveAccountUid(uid);
    // Clear any cached subscription that does not belong to this signed-in UID.
    if (state.subscription.ownerUid != uid) {
      state.setSubscription(SubscriptionStatus.free);
    }

    // Immediately verify active Paystack / Flutterwave subscription from server on sign-in
    // so paid users stay unlocked and unpaid users NEVER inherit another user's plan.
    _checkGatewaySubscription(uid: uid, email: user?.email ?? '');

    _sub = _subscriptionDoc(uid).snapshots().listen(
      (snap) {
        final data = snap.data();
        if (data != null) {
          _applyIfBetterOrAuthoritative(SubscriptionStatus.fromJson(data).forOwner(uid));
        }
        error = null;
        notifyListeners();
      },
      onError: (Object e, StackTrace st) {
        Cloud.reportError(e, st, reason: 'subscription listener');
      },
    );
  }

  /// Applies an incoming verified status if it is active (and extends or matches expiry),
  /// without letting an empty/free Firestore doc wipe out a verified Paystack/Flutterwave payment.
  void _applyIfBetterOrAuthoritative(SubscriptionStatus incoming, {bool allowDowngrade = false}) {
    if (incoming.isEntitled) {
      final cur = state.subscription;
      if (!cur.isEntitled ||
          cur.expiresAt == null ||
          (incoming.expiresAt != null && incoming.expiresAt!.isAfter(cur.expiresAt!))) {
        state.setSubscription(incoming);
      }
    } else if (allowDowngrade && !state.subscription.isSandbox) {
      state.setSubscription(SubscriptionStatus.free);
    }
  }

  /// Checks the serverless Paystack/Flutterwave status endpoint for the signed-in user.
  Future<bool> _checkGatewaySubscription({required String uid, required String email}) async {
    if (!kIsWeb) return state.isSubscribed;
    if (email.isEmpty && uid.isEmpty) return state.isSubscribed;
    try {
      final uri = Uri.parse('${Uri.base.origin}/.netlify/functions/subscription-status').replace(queryParameters: {
        if (email.isNotEmpty) 'email': email,
        if (uid.isNotEmpty) 'uid': uid,
      });
      final res = await http.get(uri).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return state.isSubscribed;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final status = SubscriptionStatus.fromJson(data).forOwner(uid);
      if (status.isEntitled) {
        _applyIfBetterOrAuthoritative(status);
        notifyListeners();
        return true;
      }
      // Authoritative: this user has no active Paystack/Flutterwave payment.
      if (state.subscription.provider == 'paystack' ||
          state.subscription.provider == 'flutterwave' ||
          state.subscription.ownerUid != uid) {
        state.setSubscription(SubscriptionStatus.free);
        notifyListeners();
      }
      return state.isSubscribed;
    } catch (e) {
      debugPrint('Gateway subscription status check skipped: $e');
      return state.isSubscribed;
    }
  }

  DocumentReference<Map<String, dynamic>> _subscriptionDoc(String uid) =>
      FirebaseFirestore.instance.collection('users').doc(uid).collection('subscription').doc('current');

  /// Fetches the latest server-verified subscription status for the signed-in user.
  Future<bool> refreshStatus() async {
    if (!sync.signedIn) return state.isSubscribed;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final u = sync.user!;
      if (kIsWeb) {
        final gatewayOk = await _checkGatewaySubscription(uid: u.uid, email: u.email ?? '');
        if (gatewayOk) return true;
      }
      if (Cloud.ready) {
        final snap = await _subscriptionDoc(u.uid).get();
        final data = snap.data();
        if (data != null) {
          _applyIfBetterOrAuthoritative(SubscriptionStatus.fromJson(data).forOwner(u.uid));
        }
      }
      return state.isSubscribed;
    } catch (e, st) {
      error = 'Could not refresh subscription status. Check your internet connection.';
      Cloud.reportError(e, st, reason: 'subscription refresh');
      return state.isSubscribed;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Starts Monthly or Annual checkout on web via Paystack or Flutterwave (Netlify Functions).
  Future<String?> startWebCheckout({
    required SubscriptionPlan plan,
    required WebPaymentGateway gateway,
  }) async {
    if (plan == SubscriptionPlan.free) return null;
    final user = sync.user;
    if (user == null) {
      return 'Sign in first so your subscription is saved to your account.';
    }
    busy = true;
    error = null;
    notifyListeners();
    try {
      final fnName = gateway == WebPaymentGateway.paystack ? 'paystack-checkout' : 'flutterwave-checkout';
      final endpoint = Uri.parse('${Uri.base.origin}/.netlify/functions/$fnName');
      final res = await http
          .post(
            endpoint,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'plan': plan.name,
              'currency': 'NGN',
              'uid': user.uid,
              'email': user.email ?? '',
              'name': state.learnerName.isNotEmpty ? state.learnerName : (user.displayName ?? 'Kirikeni Learner'),
              'callbackUrl': Uri.base.origin,
            }),
          )
          .timeout(const Duration(seconds: 20));
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode != 200 || data['authorization_url'] == null) {
        return (data['error'] as String?) ?? 'Could not start ${gateway.label} checkout.';
      }
      final checkoutUrl = Uri.parse(data['authorization_url'] as String);
      Cloud.log('checkout_start', {'provider': gateway.name, 'plan': plan.name});
      final ok = await launchUrl(checkoutUrl, webOnlyWindowName: '_self');
      if (!ok) return 'Could not open ${gateway.label} checkout. Please try again.';
      return null;
    } catch (e, st) {
      Cloud.reportError(e, st, reason: 'web checkout');
      return 'Could not start checkout. Check your internet connection and try again.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Starts Monthly or Annual In-App Purchase on Google Play / Apple App Store.
  Future<String?> startMobilePurchase(SubscriptionPlan plan) async {
    if (plan == SubscriptionPlan.free) return null;
    if (!SubscriptionConfig.hasMobileBilling) {
      return 'Google Play / App Store billing keys are not connected yet. Use Preview mode below to test unlocking lessons.';
    }
    if (!sync.signedIn) {
      return 'Sign in first so your subscription stays linked to your account if you change phones.';
    }
    // Once `purchases_flutter` (RevenueCat) is added and store products are live in
    // Google Play Console & App Store Connect, call Purchases.logIn(sync.user!.uid)
    // and Purchases.purchasePackage(...) here; RevenueCat's webhook updates Firestore.
    Cloud.log('mobile_checkout_start', {'plan': plan.name});
    return 'Connect your RevenueCat product offerings to complete store checkout.';
  }

  /// Restores an existing subscription when the user signs in on a new device.
  Future<String> restorePurchases() async {
    if (!Cloud.ready) {
      return state.isSubscribed
          ? 'Your preview subscription is active on this device.'
          : 'Sign in once Firebase is connected to restore a subscription across devices.';
    }
    if (!sync.signedIn) {
      return 'Sign in with the email you used to subscribe so we can restore your plan.';
    }
    final active = await refreshStatus();
    return active
        ? 'Welcome back! Your ${state.subscription.plan.label} is active.'
        : 'No active subscription was found for ${sync.user?.email ?? 'this account'}.';
  }

  /// Local sandbox helper so you can test the full Monthly/Annual paywall flow
  /// before connecting live Firebase, Paystack, Stripe, and RevenueCat keys.
  void activateSandboxPlan(SubscriptionPlan plan) {
    if (liveBillingReady || plan == SubscriptionPlan.free) return;
    final duration = plan == SubscriptionPlan.annual ? const Duration(days: 365) : const Duration(days: 30);
    state.setSubscription(SubscriptionStatus(
      plan: plan,
      active: true,
      expiresAt: DateTime.now().add(duration),
      provider: 'sandbox',
      willRenew: true,
    ));
    notifyListeners();
  }

  void clearSandboxPlan() {
    if (!state.subscription.isSandbox) return;
    state.setSubscription(SubscriptionStatus.free);
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    sync.removeListener(_onAuthChanged);
    super.dispose();
  }
}
