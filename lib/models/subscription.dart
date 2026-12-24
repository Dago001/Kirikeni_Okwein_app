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

  /// Firebase UID of the account that owns this entitlement.
  /// Prevents a logged-out guest or another user on the same device from inheriting it.
  final String ownerUid;

  const SubscriptionStatus({
    this.plan = SubscriptionPlan.free,
    this.active = false,
    this.expiresAt,
    this.provider = 'none',
    this.willRenew = false,
    this.ownerUid = '',
  });

  static const free = SubscriptionStatus();

  /// True when the entitlement itself is active and not expired.
  bool get isEntitled {
    if (!active || plan == SubscriptionPlan.free) return false;
    if (expiresAt == null) return true;
    return expiresAt!.isAfter(DateTime.now());
  }

  SubscriptionStatus forOwner(String uid) => SubscriptionStatus(
        plan: plan,
        active: active,
        expiresAt: expiresAt,
        provider: provider,
        willRenew: willRenew,
        ownerUid: uid,
      );

  bool get isSandbox => provider == 'sandbox';

  String get providerLabel => switch (provider) {
        'credo' => 'Credo (Web)',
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
        'ownerUid': ownerUid,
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
      ownerUid: (j['ownerUid'] as String?) ?? (j['uid'] as String?) ?? '',
    );
  }
}
