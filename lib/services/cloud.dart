import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';

/// Firebase bootstrap. Every cloud feature checks [ready] and quietly does nothing
/// when the build has no Firebase configuration, so the app always works offline.
class Cloud {
  static bool ready = false;
  static bool _shareUsage = true;

  static Future<void> init({required bool shareUsage}) async {
    _shareUsage = shareUsage;
    try {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      ready = true;
    } catch (e) {
      debugPrint('Cloud features off: $e');
      return;
    }
    if (crashReportsSupported) {
      FlutterError.onError = (details) {
        FlutterError.presentError(details);
        FirebaseCrashlytics.instance.recordFlutterFatalError(details);
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
        return true;
      };
    }
    await setShareUsage(shareUsage);
  }

  /// Crashlytics has no web SDK.
  static bool get crashReportsSupported => !kIsWeb;

  /// Learner's choice from Settings: anonymous usage statistics and crash reports.
  static Future<void> setShareUsage(bool enabled) async {
    _shareUsage = enabled;
    if (!ready) return;
    try {
      await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(enabled);
      if (crashReportsSupported) {
        // Never upload crashes from debug builds; they are developer noise.
        await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(enabled && !kDebugMode);
      }
    } catch (e) {
      debugPrint('Could not update usage sharing: $e');
    }
  }

  /// Logs an anonymous usage event. Parameter values must be strings or numbers.
  static Future<void> log(String event, [Map<String, Object>? parameters]) async {
    if (!ready || !_shareUsage) return;
    try {
      await FirebaseAnalytics.instance.logEvent(name: event, parameters: parameters);
    } catch (e) {
      debugPrint('Analytics event failed: $e');
    }
  }

  /// Reports a non-fatal error (for example a failed sync) when crash reports are on.
  static Future<void> reportError(Object error, StackTrace? stack, {String? reason}) async {
    if (!ready || !_shareUsage || !crashReportsSupported) return;
    try {
      await FirebaseCrashlytics.instance.recordError(error, stack, reason: reason);
    } catch (_) {}
  }
}
