import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class OfflinePharmacyStore {
  static const _inventoryCacheKey = 'offline.pharmacyInventory.v1';

  static Future<Map<String, Map<String, dynamic>>> getCachedInventory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_inventoryCacheKey);
    if (raw == null || raw.trim().isEmpty) return {};

    final decoded = jsonDecode(raw);
    if (decoded is! Map) return {};

    final out = <String, Map<String, dynamic>>{};
    decoded.forEach((k, v) {
      if (k is! String || v is! Map) return;
      out[k] = Map<String, dynamic>.from(v.map((kk, vv) => MapEntry(kk.toString(), vv)));
    });

    return out;
  }

  static Future<void> saveCachedInventory(Map<String, Map<String, dynamic>> inventory) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_inventoryCacheKey, jsonEncode(inventory));
  }
}
