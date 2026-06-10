import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Simple offline-first patient storage using SharedPreferences.
///
/// Goals:
/// - Show last-known patient list even when completely offline.
/// - Allow creating new patients offline.
/// - When online again, automatically sync pending patients to Firestore.
///
/// NOTE: This is intentionally lightweight (no Hive/SQLite) to avoid adding
/// dependencies. If your data grows large, we should migrate to a real local DB.
class OfflinePatientStore {
  static const _patientsCacheKey = 'offline.patientsCache.v1';
  static const _pendingPatientsKey = 'offline.pendingPatients.v1';

  /// Generates a stable id we can reuse as the Firestore document id.
  static String generateId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    final rand = (now ^ (now << 13) ^ (now >> 7)) & 0x7fffffff;
    return 'p_${now}_$rand';
  }

  static Future<List<Map<String, dynamic>>> _readList(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.trim().isEmpty) return [];

    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];

    return decoded
        .whereType<Map>()
        .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
  }

  static Future<void> _writeList(
    String key,
    List<Map<String, dynamic>> list,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(list));
  }

  /// Cached patients suitable for HomePage UI.
  /// Each item contains at least: id, name, phone, age, gender, timestampMillis.
  static Future<List<Map<String, dynamic>>> getCachedPatients() async {
    return _readList(_patientsCacheKey);
  }

  static Future<Map<String, dynamic>?> getCachedPatientById(String id) async {
    final list = await getCachedPatients();
    for (final p in list) {
      if (p['id']?.toString() == id) return p;
    }
    return null;
  }

  static Future<void> upsertCachedPatient(Map<String, dynamic> patient) async {
    final id = patient['id']?.toString();
    if (id == null || id.isEmpty) return;

    final list = await getCachedPatients();
    final idx = list.indexWhere((p) => p['id']?.toString() == id);
    if (idx >= 0) {
      list[idx] = patient;
    } else {
      list.add(patient);
    }

    // Sort newest first if timestampMillis is available.
    list.sort((a, b) {
      final at = (a['timestampMillis'] as num?)?.toInt() ?? 0;
      final bt = (b['timestampMillis'] as num?)?.toInt() ?? 0;
      return bt.compareTo(at);
    });

    await _writeList(_patientsCacheKey, list);
  }

  static Future<void> replaceCachedPatients(
    List<Map<String, dynamic>> patients,
  ) async {
    await _writeList(_patientsCacheKey, patients);
  }

  static Future<List<Map<String, dynamic>>> getPendingPatients() async {
    return _readList(_pendingPatientsKey);
  }

  static Future<void> enqueuePendingPatient(
    Map<String, dynamic> patient,
  ) async {
    final id = patient['id']?.toString();
    if (id == null || id.isEmpty) return;

    final list = await getPendingPatients();
    if (list.any((p) => p['id']?.toString() == id)) {
      return;
    }
    list.add(patient);
    await _writeList(_pendingPatientsKey, list);
  }

  static Future<void> removePendingPatient(String id) async {
    final list = await getPendingPatients();
    list.removeWhere((p) => p['id']?.toString() == id);
    await _writeList(_pendingPatientsKey, list);
  }

  static Future<void> deleteCachedPatient(String id) async {
    final list = await getCachedPatients();
    list.removeWhere((p) => p['id']?.toString() == id);
    await _writeList(_patientsCacheKey, list);
  }

  /// Attempts to upload pending patients to Firestore.
  /// Returns the number of successfully synced items.
  static Future<int> syncPendingPatients() async {
    final pending = await getPendingPatients();
    if (pending.isEmpty) return 0;

    var synced = 0;

    // Try syncing in FIFO order.
    for (final p in List<Map<String, dynamic>>.from(pending)) {
      final id = p['id']?.toString();
      if (id == null || id.isEmpty) continue;

      try {
        final timestampMillis = (p['timestampMillis'] as num?)?.toInt();
        final data = Map<String, dynamic>.from(p);

        // Convert cache timestamp -> Firestore Timestamp.
        if (timestampMillis != null) {
          data['timestamp'] = Timestamp.fromMillisecondsSinceEpoch(
            timestampMillis,
          );
        } else {
          data['timestamp'] = Timestamp.now();
        }

        // Convert nextVisitDateMillis -> Firestore Timestamp
        final nextVisitMillis = (p['nextVisitDateMillis'] as num?)?.toInt();
        if (nextVisitMillis != null) {
          data['nextVisitDate'] = Timestamp.fromMillisecondsSinceEpoch(
            nextVisitMillis,
          );
          data.remove('nextVisitDateMillis');
        }

        // Optional canonical timestamp.
        data['serverTimestamp'] = FieldValue.serverTimestamp();

        // Ensure we don't store cache-only fields on the server.
        data.remove('timestampMillis');
        data.remove('isPending');

        await FirebaseFirestore.instance
            .collection('patients')
            .doc(id)
            .set(data, SetOptions(merge: true));

        await removePendingPatient(id);
        synced += 1;
      } catch (_) {
        // Still offline (or server rejected). Stop trying for now.
        break;
      }
    }

    return synced;
  }
}
