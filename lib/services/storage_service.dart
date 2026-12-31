import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../scoring/scoring.dart';

/// Запазен мач накратко – за списъка и началния екран.
class SavedMatchInfo {
  final String id;
  final String name;
  final MatchMode mode;
  final DateTime savedAt;

  /// Въведените бордове (в отборно – поне на едната маса); null при повреден
  /// запис.
  final int? boards;

  /// Общият IMP за NS в каре и за отбор A в отборно; null, ако още няма
  /// нито един борд с IMP.
  final int? imps;

  const SavedMatchInfo({
    required this.id,
    required this.name,
    required this.mode,
    required this.savedAt,
    required this.boards,
    required this.imps,
  });

  /// Мачът не може да се прочете – остава в списъка, за да може да се изтрие.
  bool get isCorrupt => boards == null;

  /// [json] е целият запис, заедно с данните на мача.
  factory SavedMatchInfo.fromJson(Map<String, dynamic> json) {
    final mode = MatchMode.values.byName(json['mode'] as String);
    int? boards;
    int? imps;
    try {
      final data = json['matchData'] as Map<String, dynamic>;
      Match match(String key) =>
          Match.fromJson(data[key] as Map<String, dynamic>);
      if (mode == MatchMode.singleTable) {
        final single = match('singleMatch');
        if (single.gameCount > 0) {
          imps = MatchScoring.single(single).getTotalImps(perspectiveNS: true);
        }
        boards = single.gameCount;
      } else {
        final team = TeamMatch(
          table1: match('table1'),
          table2: match('table2'),
          adjustments: TeamAdjustments.fromJson(
            data['adjustments'] as Map<String, dynamic>?,
          ),
        );
        if (team.scoredBoards.isNotEmpty) imps = team.getTotalImpsForTeamA();
        boards = team.allBoards.length;
      }
    } catch (_) {
      // Името и датата се виждат, но мачът е отбелязан като повреден.
    }
    return SavedMatchInfo(
      id: json['id'] as String,
      name: json['name'] as String,
      mode: mode,
      savedAt: DateTime.parse(json['savedAt'] as String),
      boards: boards,
      imps: imps,
    );
  }
}

/// Сервиз за запазване и зареждане на мачове.
class StorageService {
  static const String _matchPrefix = 'match_';

  /// Създава нов мач или обновява съществуващ по id.
  /// Връща id-то на записа.
  static Future<String> saveMatch({
    required String? id,
    required MatchMode mode,
    required Match? singleMatch,
    required Match? table1,
    required Match? table2,
    required String name,
    TeamAdjustments adjustments = const TeamAdjustments(),
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final effectiveId = id ?? DateTime.now().millisecondsSinceEpoch.toString();
    final savedAt = DateTime.now();

    final matchData = <String, dynamic>{
      'mode': mode.name,
      if (singleMatch != null) 'singleMatch': singleMatch.toJson(),
      if (table1 != null) 'table1': table1.toJson(),
      if (table2 != null) 'table2': table2.toJson(),
      if (!adjustments.isEmpty) 'adjustments': adjustments.toJson(),
    };

    final entry = {
      'id': effectiveId,
      'name': name,
      'mode': mode.name,
      'savedAt': savedAt.toIso8601String(),
      'matchData': matchData,
    };

    await prefs.setString('$_matchPrefix$effectiveId', jsonEncode(entry));
    return effectiveId;
  }

  /// Всички запазени мачове, последно променените първи.
  static Future<List<SavedMatchInfo>> getAllSavedMatches() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => k.startsWith(_matchPrefix));
    final list = <SavedMatchInfo>[];
    for (final key in keys) {
      final jsonString = prefs.getString(key);
      if (jsonString == null) continue;
      try {
        final map = jsonDecode(jsonString) as Map<String, dynamic>;
        list.add(SavedMatchInfo.fromJson(map));
      } catch (_) {
        // Повреден запис: показваме го, за да може да се изтрие от списъка.
        list.add(
          SavedMatchInfo(
            id: key.substring(_matchPrefix.length),
            name: 'Повреден запис',
            mode: MatchMode.singleTable,
            savedAt: DateTime.fromMillisecondsSinceEpoch(0),
            boards: null,
            imps: null,
          ),
        );
      }
    }
    return list..sort((a, b) => b.savedAt.compareTo(a.savedAt));
  }

  /// Зарежда данните на конкретен мач по id.
  static Future<Map<String, dynamic>?> loadMatchData(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_matchPrefix$id';
    final jsonString = prefs.getString(key);
    if (jsonString == null) return null;
    final map = jsonDecode(jsonString) as Map<String, dynamic>;
    return map['matchData'] as Map<String, dynamic>;
  }

  /// Сменя името на запазен мач; датата и данните остават същите.
  static Future<void> renameMatch(String id, String name) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_matchPrefix$id';
    final jsonString = prefs.getString(key);
    if (jsonString == null) return;
    final map = jsonDecode(jsonString) as Map<String, dynamic>;
    await prefs.setString(key, jsonEncode({...map, 'name': name}));
  }

  /// Изтрива мач по id и връща записа му за [restoreMatch].
  static Future<String?> deleteMatch(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_matchPrefix$id';
    final entry = prefs.getString(key);
    await prefs.remove(key);
    return entry;
  }

  /// Връща изтрит мач точно както е бил.
  static Future<void> restoreMatch(String id, String entry) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_matchPrefix$id', entry);
  }
}
