import 'package:flutter/foundation.dart';

/// Central configuration for Kirikeni Okwèin 2.0 subscriptions and billing.
///
/// Edit the placeholder prices below whenever you finalize your NGN / USD pricing.
/// Live API endpoints and public mobile SDK keys can be injected at build time via
/// `--dart-define=...` so secrets are never committed to source control.
class SubscriptionConfig {
  static const webOrigin = 'https://language.wakirike.org';
  static const termsUrl = '$webOrigin/terms';
  static const privacyUrl = '$webOrigin/privacy';

  /// Base URL of your deployed backend for dynamic lessons, uploaded videos, and billing,
  /// e.g. `https://api.okwein.wakirike.org` (or `http://localhost:8787` locally).
  /// Leave empty to run purely from the bundled offline content + sandbox billing.
  static const contentApiUrl = String.fromEnvironment('CONTENT_API_URL');
  static const billingApiUrl = String.fromEnvironment('BILLING_API_URL');

  /// RevenueCat public SDK keys for Google Play and Apple App Store.
  static const revenueCatAndroidKey = String.fromEnvironment('REVENUECAT_ANDROID_KEY');
  static const revenueCatIosKey = String.fromEnvironment('REVENUECAT_IOS_KEY');

  /// Store product identifiers (must match Google Play Console, App Store Connect,
  /// RevenueCat, Paystack plans, and Stripe price IDs).
  static const monthlyProductId = 'kirikeni_monthly';
  static const annualProductId = 'kirikeni_annual';

  // Editable placeholder prices shown in the UI until live store offerings load.
  static const monthlyNgnLabel = '₦2,500';
  static const annualNgnLabel = '₦20,000';
  static const monthlyUsdLabel = r'$4.99';
  static const annualUsdLabel = r'$39.99';
  static const annualSavingsBadge = 'Save 33%';

  static bool get hasWebBilling => billingApiUrl.trim().isNotEmpty;
  static bool get hasMobileBilling =>
      revenueCatAndroidKey.trim().isNotEmpty || revenueCatIosKey.trim().isNotEmpty;

  /// Effective backend API URL: uses `--dart-define=CONTENT_API_URL=...` when provided,
  /// and automatically falls back to `http://localhost:8787` in local debug builds on web.
  static String get effectiveContentApiUrl {
    if (contentApiUrl.trim().isNotEmpty) return contentApiUrl.trim();
    if (kDebugMode && kIsWeb) return 'http://localhost:8787';
    return '';
  }
}
