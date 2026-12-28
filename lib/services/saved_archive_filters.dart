import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'position_search.dart';

class SavedArchiveFilter {
  const SavedArchiveFilter(this.name, {this.player, this.result, this.fen});
  final String name;
  final String? player, result, fen;

  Map<String, Object?> toJson() => {'name': name, 'player': player, 'result': result, 'fen': fen};

  factory SavedArchiveFilter.fromJson(Map<String, dynamic> json) {
    final fen = json['fen'] as String?;
    final result = json['result'] as String?;
    return SavedArchiveFilter(json['name'] as String, player: json['player'] as String?,
      result: const {'1-0', '0-1', '1/2-1/2', '*'}.contains(result) ? result : null,
      fen: fen != null && isSearchFen(fen) ? fen : null);
  }
}

/// Filters are keyed by stable archive path, so renaming a base keeps them.
class SavedArchiveFilters {
  const SavedArchiveFilters(this.archivePath);
  final String archivePath;
  String get _key => 'native_saved_filters_v1:$archivePath';

  Future<List<SavedArchiveFilter>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((item) => SavedArchiveFilter.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<void> save(SavedArchiveFilter filter) async {
    final filters = await load();
    filters.removeWhere((item) => item.name.toLowerCase() == filter.name.toLowerCase());
    filters.add(filter);
    await _write(filters);
  }

  Future<void> remove(String name) async {
    final filters = await load();
    filters.removeWhere((item) => item.name == name);
    await _write(filters);
  }

  Future<void> _write(List<SavedArchiveFilter> filters) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_key, jsonEncode(filters.map((item) => item.toJson()).toList()))) {
      throw StateError('No se guardaron los filtros');
    }
  }
}
