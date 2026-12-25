import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A local spaced-review item backed by the original PGN, never a rewritten game.
class RepertoireItem {
  const RepertoireItem({required this.id, required this.raw, required this.side,
    required this.due, required this.intervalDays});
  final String id;
  final String raw;
  final String side;
  final DateTime due;
  final int intervalDays;

  factory RepertoireItem.fromJson(Map<String, dynamic> json) => RepertoireItem(
    id: json['id'] as String, raw: json['raw'] as String, side: json['side'] as String,
    due: DateTime.parse(json['due'] as String), intervalDays: json['intervalDays'] as int);
  Map<String, Object> toJson() => {'id': id, 'raw': raw, 'side': side,
    'due': due.toUtc().toIso8601String(), 'intervalDays': intervalDays};
}

class RepertoireStore {
  static const _key = 'repertoire_items_v1';

  Future<List<RepertoireItem>> all() async {
    final prefs = await SharedPreferences.getInstance();
    final source = prefs.getString(_key);
    if (source == null) return [];
    final decoded = jsonDecode(source) as List;
    return decoded.map((item) => RepertoireItem.fromJson(Map<String, dynamic>.from(item as Map))).toList();
  }

  Future<bool> add(String raw, String side, {DateTime? now}) async {
    if (side != 'white' && side != 'black') throw ArgumentError.value(side, 'side');
    final items = await all();
    if (items.any((item) => item.raw == raw && item.side == side)) return false;
    final time = (now ?? DateTime.now()).toUtc();
    items.add(RepertoireItem(id: '${time.microsecondsSinceEpoch}-${items.length}', raw: raw,
      side: side, due: time, intervalDays: 0));
    await _save(items);
    return true;
  }

  Future<void> grade(String id, {required bool remembered, DateTime? now}) async {
    final items = await all();
    final index = items.indexWhere((item) => item.id == id);
    if (index < 0) throw StateError('No existe el estudio.');
    final item = items[index];
    final interval = !remembered ? 1 : item.intervalDays < 1 ? 1 :
        item.intervalDays < 3 ? 3 : item.intervalDays < 7 ? 7 :
        item.intervalDays < 14 ? 14 : item.intervalDays < 30 ? 30 : 60;
    final time = (now ?? DateTime.now()).toUtc();
    items[index] = RepertoireItem(id: item.id, raw: item.raw, side: item.side,
      due: time.add(Duration(days: interval)), intervalDays: interval);
    await _save(items);
  }

  Future<void> remove(String id) async {
    final items = await all();
    items.removeWhere((item) => item.id == id);
    await _save(items);
  }

  Future<void> _save(List<RepertoireItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    final ok = await prefs.setString(_key, jsonEncode(items.map((item) => item.toJson()).toList()));
    if (!ok) throw StateError('No se pudo guardar el repertorio.');
  }
}
