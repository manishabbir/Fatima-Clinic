import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Offline cache for drug history used by the prescription autocomplete.
///
/// Stores a JSON list of drug objects in SharedPreferences.
class OfflineDrugStore {
  static const _drugsCacheKey = 'offline.drugsCache.v1';

  static Future<List<Map<String, dynamic>>> getCachedDrugs() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_drugsCacheKey);
    if (raw == null || raw.trim().isEmpty) return [];

    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];

    return decoded
        .whereType<Map>()
        .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
  }

  static Future<void> replaceCachedDrugs(List<Map<String, dynamic>> drugs) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_drugsCacheKey, jsonEncode(drugs));
  }

  /// Upsert a drug record (keyed by drugName).
  static Future<void> upsertDrug({
    required String drugName,
    required Map<String, dynamic> drug,
    int? lastUsedMillis,
  }) async {
    final name = drugName.trim();
    if (name.isEmpty) return;

    final list = await getCachedDrugs();
    final idx = list.indexWhere((d) => d['drugName']?.toString().trim() == name);

    final record = Map<String, dynamic>.from(drug);
    record['drugName'] = name;
    record['lastUsedMillis'] = lastUsedMillis ?? DateTime.now().millisecondsSinceEpoch;

    if (idx >= 0) {
      list[idx] = record;
    } else {
      list.add(record);
    }

    list.sort((a, b) {
      final at = (a['lastUsedMillis'] as num?)?.toInt() ?? 0;
      final bt = (b['lastUsedMillis'] as num?)?.toInt() ?? 0;
      return bt.compareTo(at);
    });

    await replaceCachedDrugs(list);
  }
}
