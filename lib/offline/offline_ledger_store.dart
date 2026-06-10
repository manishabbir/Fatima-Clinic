import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

class OfflineLedgerStore {
  static const _ledgerCacheKey = 'offline.ledgerCache.v1';
  static const _pendingLedgerKey = 'offline.pendingLedger.v1';

  static String generateId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    final rand = (now ^ (now << 13) ^ (now >> 7)) & 0x7fffffff;
    return 'txn_${now}_$rand';
  }

  static Future<List<Map<String, dynamic>>> _readList(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.trim().isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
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

  static Future<List<Map<String, dynamic>>> getCachedTransactions() async {
    final list = await _readList(_ledgerCacheKey);
    list.sort((a, b) {
      final at = (a['timeMillis'] as num?)?.toInt() ?? 0;
      final bt = (b['timeMillis'] as num?)?.toInt() ?? 0;
      return bt.compareTo(at);
    });
    return list;
  }

  static Future<void> upsertTransaction(Map<String, dynamic> txn) async {
    final id = txn['id']?.toString();
    if (id == null) return;
    final list = await getCachedTransactions();
    final idx = list.indexWhere((t) => t['id'] == id);
    if (idx >= 0) {
      list[idx] = txn;
    } else {
      list.add(txn);
    }
    // Sort descending
    list.sort((a, b) {
      final at = (a['timeMillis'] as num?)?.toInt() ?? 0;
      final bt = (b['timeMillis'] as num?)?.toInt() ?? 0;
      return bt.compareTo(at);
    });
    await _writeList(_ledgerCacheKey, list);
  }

  static Future<void> replaceCachedTransactions(
    List<Map<String, dynamic>> list,
  ) async {
    await _writeList(_ledgerCacheKey, list);
  }

  static Future<void> deleteTransaction(String id) async {
    final list = await getCachedTransactions();
    list.removeWhere((t) => t['id'] == id);
    await _writeList(_ledgerCacheKey, list);

    final pending = await _readList(_pendingLedgerKey);
    pending.removeWhere((t) => t['id'] == id);
    await _writeList(_pendingLedgerKey, pending);
  }

  static Future<void> enqueuePendingTransaction(
    Map<String, dynamic> txn,
  ) async {
    final list = await _readList(_pendingLedgerKey);
    if (!list.any((t) => t['id'] == txn['id'])) {
      list.add(txn);
      await _writeList(_pendingLedgerKey, list);
    }
  }

  static Future<void> removePendingTransaction(String id) async {
    final list = await _readList(_pendingLedgerKey);
    list.removeWhere((t) => t['id'] == id);
    await _writeList(_pendingLedgerKey, list);
  }

  static Future<void> syncPendingTransactions() async {
    final pending = await _readList(_pendingLedgerKey);
    if (pending.isEmpty) return;

    for (final p in List<Map<String, dynamic>>.from(pending)) {
      final id = p['id']?.toString();
      if (id == null) continue;

      try {
        final data = Map<String, dynamic>.from(p);
        final timeMillis = (data['timeMillis'] as num?)?.toInt();
        if (timeMillis != null) {
          data['time'] = Timestamp.fromMillisecondsSinceEpoch(timeMillis);
        } else {
          data['time'] = Timestamp.now();
        }
        data.remove('timeMillis');
        data.remove('isPending');

        await FirebaseFirestore.instance
            .collection('ledger')
            .doc(id)
            .set(data, SetOptions(merge: true));
        await removePendingTransaction(id);
      } catch (_) {
        // Stop syncing if error (likely offline)
        break;
      }
    }
  }
}
