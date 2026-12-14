import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/subscription_config.dart';
import '../data/content_repository.dart';

/// Pulls newly uploaded lessons, vocabulary items, custom topics, and video lessons
/// from the Kirikeni Okwèin CMS backend (`GET /api/content`) and caches them locally
/// so learners still see them offline.
class RemoteContentService extends ChangeNotifier {
  static const _cacheKey = 'kirikeni_remote_content_v1';

  final ContentRepository content;
  final SharedPreferences? _prefs;
  final String apiBaseUrl;

  bool syncing = false;
  DateTime? lastSynced;
  String? error;

  RemoteContentService(this.content, [this._prefs, String? apiUrl])
      : apiBaseUrl = (apiUrl ?? SubscriptionConfig.effectiveContentApiUrl).trim();

  bool get configured => apiBaseUrl.isNotEmpty;

  void start() {
    _loadCache();
    if (configured) refresh();
  }

  void _loadCache() {
    final raw = _prefs?.getString(_cacheKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      content.mergeRemoteContent(data);
    } catch (e) {
      debugPrint('Could not read cached remote content: $e');
    }
  }

  Future<bool> refresh() async {
    if (!configured || syncing) return false;
    syncing = true;
    error = null;
    notifyListeners();
    try {
      final base = apiBaseUrl.replaceAll(RegExp(r'/$'), '');
      final res = await http.get(Uri.parse('$base/api/content')).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        error = 'Content server returned HTTP ${res.statusCode}.';
        return false;
      }
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      content.mergeRemoteContent(data);
      await _prefs?.setString(_cacheKey, res.body);
      lastSynced = DateTime.now();
      return true;
    } catch (e) {
      error = 'Could not reach content server.';
      debugPrint('Remote content sync failed: $e');
      return false;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }
}
