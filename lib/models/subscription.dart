import 'package:cloud_firestore/cloud_firestore.dart';

enum SubscriptionPlan {
  free,
  monthly,
  annual;

  String get label => switch (this) {
        SubscriptionPlan.free => 'Free plan',
        SubscriptionPlan.monthly => 'Monthly plan',
        SubscriptionPlan.annual => 'Annual plan',
      };
}

/// Verified subscription entitlement cached locally for offline-first learning
/// and synchronized from Firestore (`users/{uid}/subscription/current`).
class SubscriptionStatus {
  final SubscriptionPlan plan;
  final bool active;
  final DateTime? expiresAt;
  final String provider;
  final bool willRenew;

  const SubscriptionStatus({
    this.plan = SubscriptionPlan.free,
    this.active = false,
    this.expiresAt,
    this.provider = 'none',
    this.willRenew = false,
  });

  static const free = SubscriptionStatus();

  /// True when the learner currently has full access to all lessons.
  bool get isEntitled {
    if (!active || plan == SubscriptionPlan.free) return false;
    if (expiresAt == null) return true;
    return expiresAt!.isAfter(DateTime.now());
  }

  bool get isSandbox => provider == 'sandbox';

  String get providerLabel => switch (provider) {
        'paystack' => 'Paystack (Web)',
        'flutterwave' => 'Flutterwave (Web)',
        'stripe' => 'Stripe (Web)',
        'google_play' => 'Google Play',
        'app_store' => 'App Store',
        'sandbox' => 'Preview mode',
        _ => 'Free',
      };

  Map<String, dynamic> toJson() => {
        'plan': plan.name,
        'active': active,
        'expiresAt': expiresAt?.millisecondsSinceEpoch,
        'provider': provider,
        'willRenew': willRenew,
      };

  factory SubscriptionStatus.fromJson(Map<String, dynamic> j) {
    final planName = j['plan'] as String? ?? 'free';
    final plan = SubscriptionPlan.values.asNameMap()[planName] ?? SubscriptionPlan.free;
    final rawExpires = j['expiresAt'];
    DateTime? expiresAt;
    if (rawExpires is int) {
      expiresAt = DateTime.fromMillisecondsSinceEpoch(rawExpires);
    } else if (rawExpires is Timestamp) {
      expiresAt = rawExpires.toDate();
    } else if (rawExpires is String) {
      expiresAt = DateTime.tryParse(rawExpires);
    }
    return SubscriptionStatus(
      plan: plan,
      active: j['active'] as bool? ?? false,
      expiresAt: expiresAt,
      provider: j['provider'] as String? ?? 'none',
      willRenew: j['willRenew'] as bool? ?? false,
    );
  }
}
