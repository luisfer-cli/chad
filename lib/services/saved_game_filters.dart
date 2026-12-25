import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/game_filter.dart';
import 'position_search.dart';

class SavedGameFilter {
  const SavedGameFilter({required this.name, required this.filter, required this.query, required this.sort,
    this.fen, this.descending = false});
  final String name;
  final GameFilter filter;
  final String query, sort;
  final String? fen;
  final bool descending;

  Map<String, Object?> toJson() => {'name': name, 'filter': filter.toJson(), 'query': query,
    'sort': sort, 'fen': fen, 'descending': descending};
  factory SavedGameFilter.fromJson(Map<String, dynamic> json) => SavedGameFilter(
    name: json['name'] as String,
    filter: GameFilter.fromJson(Map<String, dynamic>.from(json['filter'] as Map)),
    query: json['query'] is String ? json['query'] as String : '',
    fen: json['fen'] is String && isSearchFen(json['fen'] as String) ? json['fen'] as String : null,
    descending: json['descending'] == true,
    sort: ['original', 'white', 'black', 'event', 'site', 'round', 'eco', 'whiteElo', 'blackElo', 'date', 'result'].contains(json['sort'])
      ? json['sort'] as String : 'original',
  );
}

class SavedGameFilters {
  static const _key = 'saved_game_filters_v1';

  Future<List<SavedGameFilter>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = prefs.getString(_key);
    if (encoded == null) return [];
    final values = jsonDecode(encoded) as List;
    return values.map((item) => SavedGameFilter.fromJson(Map<String, dynamic>.from(item as Map))).toList();
  }

  Future<void> save(List<SavedGameFilter> filters) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_key, jsonEncode(filters.map((item) => item.toJson()).toList()))) {
      throw StateError('No se pudieron guardar los filtros.');
    }
  }
}
