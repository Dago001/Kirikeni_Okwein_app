import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/subscription_config.dart';
import '../data/app_state.dart';
import '../models/subscription.dart';
import 'cloud.dart';
import 'sync_service.dart';

enum WebPaymentGateway {
  paystack,
  stripe;

  String get label => switch (this) {
        WebPaymentGateway.paystack => 'Paystack (NGN)',
        WebPaymentGateway.stripe => 'Stripe (USD)',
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
    _onAuthChanged();
  }

  void _onAuthChanged() {
    if (!Cloud.ready) return;
    final uid = sync.user?.uid;
    if (uid == _listeningUid) return;
    _sub?.cancel();
    _sub = null;
    _listeningUid = uid;

    if (uid == null) {
      // Clear cached cloud entitlement on sign-out so another user on this device
      // does not inherit the previous account's subscription.
      if (!state.subscription.isSandbox && state.subscription.active) {
        state.setSubscription(SubscriptionStatus.free);
      }
      notifyListeners();
      return;
    }

    _sub = _subscriptionDoc(uid).snapshots().listen(
      (snap) {
        final data = snap.data();
        if (data == null) {
          if (!state.subscription.isSandbox) {
            state.setSubscription(SubscriptionStatus.free);
          }
        } else {
          state.setSubscription(SubscriptionStatus.fromJson(data));
        }
        error = null;
        notifyListeners();
      },
      onError: (Object e, StackTrace st) {
        Cloud.reportError(e, st, reason: 'subscription listener');
      },
    );
  }

  DocumentReference<Map<String, dynamic>> _subscriptionDoc(String uid) =>
      FirebaseFirestore.instance.collection('users').doc(uid).collection('subscription').doc('current');

  /// Fetches the latest server-verified subscription status for the signed-in user.
  Future<bool> refreshStatus() async {
    if (!Cloud.ready || !sync.signedIn) return state.isSubscribed;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final snap = await _subscriptionDoc(sync.user!.uid).get();
      final data = snap.data();
      state.setSubscription(data == null ? SubscriptionStatus.free : SubscriptionStatus.fromJson(data));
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

  /// Starts Monthly or Annual checkout on `https://okwein.wakirike.org` via Paystack or Stripe.
  Future<String?> startWebCheckout({
    required SubscriptionPlan plan,
    required WebPaymentGateway gateway,
  }) async {
    if (plan == SubscriptionPlan.free) return null;
    if (!SubscriptionConfig.hasWebBilling) {
      return 'Live web checkout is not connected yet. Use Preview mode below to test unlocking lessons.';
    }
    final user = sync.user;
    if (user == null) {
      return 'Sign in first so your subscription is saved to your account.';
    }
    busy = true;
    error = null;
    notifyListeners();
    try {
      final base = SubscriptionConfig.billingApiUrl.replaceAll(RegExp(r'/$'), '');
      final uri = Uri.parse('$base/createCheckout').replace(queryParameters: {
        'provider': gateway.name,
        'plan': plan.name,
        'uid': user.uid,
        if (user.email != null) 'email': user.email!,
        'returnUrl': '${SubscriptionConfig.webOrigin}/?checkout=success',
      });
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) return 'Could not open checkout page. Please try again.';
      Cloud.log('checkout_start', {'provider': gateway.name, 'plan': plan.name});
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
