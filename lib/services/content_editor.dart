import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/content_repository.dart';
import '../models/content.dart';
import 'cloud.dart';

/// In-app content editing: correct English labels, add verified Kirikeni spellings
/// and notes, without touching the Python pipeline.
///
/// * Every edit is saved on the device straight away and applied to the app.
/// * Approved editors (a document at editors/{uid} in Firestore) also publish their
///   edits to content_overrides/{itemId}, which every copy of the app downloads.
/// * Edits export as CSV in the tools/translations.csv format, so they can be
///   built into the next release with tools/build_content.py.
class ContentEditor extends ChangeNotifier {
  static const _localKey = 'content_local_v1';
  static const _remoteKey = 'content_remote_v1';
  static const _fetchedKey = 'content_remote_fetched_v1';

  final ContentRepository content;
  final SharedPreferences? _prefs;
  final Map<String, ItemOverride> local = {};
  final Map<String, ItemOverride> remote = {};
  bool isEditor = false;
  String? editorEmail;

  ContentEditor(this.content, [this._prefs]) {
    _read(_localKey, local);
    _read(_remoteKey, remote);
    _apply();
  }

  /// Bundled content < published corrections < this device's unpublished edits (newest wins).
  Map<String, ItemOverride> get effective {
    final out = Map.of(remote);
    local.forEach((id, o) {
      final r = out[id];
      if (r == null || o.updatedAt >= r.updatedAt) out[id] = o;
    });
    return out;
  }

  int get verifiedSpellings => content.allItems.where((i) => i.hasKirikeni).length;

  void start() {
    if (!Cloud.ready) return;
    fetchPublished();
    FirebaseAuth.instance.authStateChanges().listen((u) async {
      editorEmail = u?.email;
      isEditor = false;
      if (u != null) {
        try {
          isEditor = (await FirebaseFirestore.instance.collection('editors').doc(u.uid).get()).exists;
        } catch (_) {}
      }
      notifyListeners();
    });
  }

  /// Downloads corrections published since the last check (cheap: only changed items).
  Future<void> fetchPublished() async {
    if (!Cloud.ready) return;
    try {
      final since = _prefs?.getInt(_fetchedKey) ?? 0;
      final snap = await FirebaseFirestore.instance
          .collection('content_overrides')
          .where('updatedAt', isGreaterThan: since)
          .get();
      var newest = since;
      for (final d in snap.docs) {
        final o = ItemOverride.fromJson(d.data());
        remote[d.id] = o;
        if (o.updatedAt > newest) newest = o.updatedAt;
      }
      if (snap.docs.isNotEmpty) {
        _write(_remoteKey, remote);
        _prefs?.setInt(_fetchedKey, newest);
        _apply();
      }
    } catch (e, st) {
      Cloud.reportError(e, st, reason: 'content fetch');
    }
  }

  /// Saves an edit. Returns true if it was also published to all users.
  Future<bool> save(String itemId, {required String english, required String kirikeni, required String note, String? reviewedBy}) async {
    final base = content.original(itemId);
    if (base == null) return false;
    final o = ItemOverride(
      english: english.trim() == base.english ? null : english.trim(),
      kirikeni: kirikeni.trim(),
      note: note.trim(),
      reviewedBy: reviewedBy?.trim().isEmpty == true ? null : reviewedBy?.trim(),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      editor: editorEmail,
    );
    local[itemId] = o;
    _write(_localKey, local);
    _apply();
    Cloud.log('content_edit', {'item': itemId});
    if (!isEditor) return false;
    try {
      await FirebaseFirestore.instance.collection('content_overrides').doc(itemId).set(o.toJson());
      remote[itemId] = o;
      local.remove(itemId);
      _write(_localKey, local);
      _write(_remoteKey, remote);
      _apply();
      return true;
    } catch (e, st) {
      Cloud.reportError(e, st, reason: 'content publish');
      return false;
    }
  }

  /// Publishes all of this device's edits (for an editor who edited while offline).
  Future<int> publishLocal() async {
    if (!isEditor) return 0;
    var count = 0;
    for (final e in Map.of(local).entries) {
      try {
        await FirebaseFirestore.instance.collection('content_overrides').doc(e.key).set(e.value.toJson());
        remote[e.key] = e.value;
        local.remove(e.key);
        count++;
      } catch (_) {}
    }
    _write(_localKey, local);
    _write(_remoteKey, remote);
    _apply();
    return count;
  }

  void discardLocal() {
    local.clear();
    _write(_localKey, local);
    _apply();
  }

  /// CSV in tools/translations.csv format, covering every item.
  String exportCsv() {
    final eff = effective;
    final b = StringBuffer('id,topic,english,kirikeni,reviewed_by,english_override,note\n');
    for (final t in content.topics) {
      for (final id in t.itemIds) {
        final base = content.original(id)!;
        final o = eff[id];
        b.writeln([
          id,
          t.id,
          base.english,
          o?.kirikeni ?? base.kirikeni,
          o?.reviewedBy ?? '',
          o?.english ?? '',
          o?.note ?? base.note,
        ].map(_csv).join(','));
      }
    }
    return b.toString();
  }

  /// Imports rows in the same CSV format as edits on this device. Returns rows changed.
  int importCsv(String text) {
    final rows = _parseCsv(text.trim());
    if (rows.length < 2) return 0;
    final header = rows.first.map((h) => h.trim().toLowerCase()).toList();
    int col(String name) => header.indexOf(name);
    final idC = col('id'), kC = col('kirikeni'), eC = col('english_override'), nC = col('note'), rC = col('reviewed_by');
    if (idC < 0) return 0;
    String cell(List<String> r, int c) => c >= 0 && c < r.length ? r[c].trim() : '';
    final now = DateTime.now().millisecondsSinceEpoch;
    var changed = 0;
    for (final r in rows.skip(1)) {
      final id = cell(r, idC);
      final item = content.item(id);
      if (item == null) continue;
      final k = cell(r, kC), e = cell(r, eC), n = cell(r, nC);
      if (k == item.kirikeni && (e.isEmpty || e == item.english) && n == item.note) continue;
      local[id] = ItemOverride(
        kirikeni: k,
        english: e.isEmpty ? null : e,
        note: n,
        reviewedBy: cell(r, rC).isEmpty ? null : cell(r, rC),
        updatedAt: now,
        editor: editorEmail,
      );
      changed++;
    }
    _write(_localKey, local);
    _apply();
    return changed;
  }

  void _apply() {
    content.applyOverrides(effective);
    notifyListeners();
  }

  void _read(String key, Map<String, ItemOverride> into) {
    final raw = _prefs?.getString(key);
    if (raw == null) return;
    try {
      (jsonDecode(raw) as Map<String, dynamic>)
          .forEach((k, v) => into[k] = ItemOverride.fromJson(Map<String, dynamic>.from(v as Map)));
    } catch (e) {
      debugPrint('Could not read $key: $e');
    }
  }

  void _write(String key, Map<String, ItemOverride> map) =>
      _prefs?.setString(key, jsonEncode({for (final e in map.entries) e.key: e.value.toJson()}));

  static String _csv(String v) => v.contains(RegExp(r'[",\n]')) ? '"${v.replaceAll('"', '""')}"' : v;

  /// Minimal RFC 4180 parser (quoted fields, doubled quotes, newlines in quotes).
  static List<List<String>> _parseCsv(String text) {
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var quoted = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (quoted) {
        if (c == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            quoted = false;
          }
        } else {
          field.write(c);
        }
      } else if (c == '"') {
        quoted = true;
      } else if (c == ',') {
        row.add(field.toString());
        field.clear();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        row.add(field.toString());
        field.clear();
        rows.add(row);
        row = <String>[];
      } else {
        field.write(c);
      }
    }
    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      rows.add(row);
    }
    return rows;
  }
}
