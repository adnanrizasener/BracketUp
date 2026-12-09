import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'tournament_database.dart';

/// The file is not a usable BracketUp backup. Raised before anything is
/// written, or inside the import transaction so nothing is kept.
class BackupFormatException implements Exception {
  const BackupFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What to do with a backup tournament that already exists on this device.
enum BackupConflictChoice { skip, keepBoth, replace }

class BackupImportResult {
  const BackupImportResult({
    required this.imported,
    required this.skipped,
    required this.replaced,
  });
  final int imported;
  final int skipped;
  final int replaced;
}

/// A table copied into backups. [id] tables keep their row id in the file so
/// other rows can refer to it; [refs] columns hold such ids and are remapped
/// to the new ids on import. `tournament_id` is implied by the nesting.
class _Table {
  const _Table(this.columns, {this.id = false, this.refs = const {}});
  final List<String> columns;
  final bool id;
  final Map<String, String> refs;
  Set<String> get keys => {if (id) 'id', ...refs.keys, ...columns};
}

// Insert order: every table only refers to tables listed before it.
const _tables = <String, _Table>{
  'tournaments': _Table([
    'name',
    'game',
    'format',
    'team_size',
    'players',
    'finished',
    'winner_only',
    'show_stats',
    'win_points',
    'draw_points',
    'loss_points',
  ], id: true),
  'players': _Table(['name', 'name_key', 'elo'], id: true),
  'matches': _Table([
    'status',
    'played_at',
    'home_club',
    'away_club',
    'round_number',
    'fixture_slot',
    'is_bye',
  ], id: true),
  'match_participants': _Table(
    ['side', 'position'],
    refs: {'match_id': 'matches', 'player_id': 'players'},
  ),
  'match_results': _Table(
    ['home_score', 'away_score', 'winner_side'],
    refs: {'match_id': 'matches'},
  ),
  'chess_settings': _Table([
    'rounds',
    'pairing_mode',
    'tie_breaks',
    'draw_seed',
    'revision',
  ]),
  'chess_rounds': _Table(['number', 'created_at'], id: true),
  'chess_boards': _Table(
    ['board', 'result'],
    refs: {
      'round_id': 'chess_rounds',
      'white_id': 'players',
      'black_id': 'players',
    },
  ),
  'chess_byes': _Table(
    ['board', 'awarded_half_points'],
    refs: {'round_id': 'chess_rounds', 'player_id': 'players'},
  ),
};

const _formats = {
  'Season Tracker',
  'Round Robin',
  'Knockout',
  'Free Play',
  'League',
  'Swiss',
};

/// Matches a backup tournament to an existing one: same name (ignoring case
/// and surrounding spaces), game and format.
String tournamentIdentity(String name, String game, String format) =>
    '${name.trim().toLowerCase()}\u0000$game\u0000$format';

/// One tournament of a backup: its rows per table, with the ids of the
/// device that wrote the file.
class BackupTournament {
  BackupTournament._(this.tables);
  final Map<String, List<Map<String, Object?>>> tables;
  Map<String, Object?> get _row => tables['tournaments']!.single;
  String get name => _row['name'] as String;
  String get game => _row['game'] as String;
  String get format => _row['format'] as String;
  bool get finished => _row['finished'] == 1;
  String get identity => tournamentIdentity(name, game, format);
}

/// A validated backup file (JSON). Every tournament with its players, matches,
/// results and chess rounds; standings are derived, so they are not stored.
class TournamentBackup {
  TournamentBackup._(this.tournaments);
  static const formatName = 'bracketup-backup';
  static const formatVersion = 1;
  final List<BackupTournament> tournaments;

  static Future<Map<String, Object?>> export(DatabaseExecutor tx) async => {
    'format': formatName,
    'version': formatVersion,
    'schemaVersion': TournamentDatabase.schemaVersion,
    'exportedAt': DateTime.now().toUtc().toIso8601String(),
    'tournaments': [
      for (final row in await tx.query(
        'tournaments',
        columns: ['id'],
        orderBy: 'id ASC',
      ))
        {
          for (final MapEntry(key: name, value: table) in _tables.entries)
            name: await tx.query(
              name,
              columns: table.keys.toList(),
              where: name == 'tournaments' ? 'id = ?' : 'tournament_id = ?',
              whereArgs: [row['id']],
              orderBy: 'rowid ASC',
            ),
        },
    ],
  };

  /// Checks the structure and every reference, so a damaged file fails here
  /// with a message instead of half-way through the import.
  factory TournamentBackup.parse(String text) {
    Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw const BackupFormatException('This file is not a BracketUp backup.');
    }
    if (json is! Map<String, Object?> || json['format'] != formatName) {
      throw const BackupFormatException('This file is not a BracketUp backup.');
    }
    final version = json['version'];
    final schema = json['schemaVersion'];
    if (version is! int || schema is! int) {
      throw const BackupFormatException('The backup file is damaged.');
    }
    if (version > formatVersion || schema > TournamentDatabase.schemaVersion) {
      throw const BackupFormatException(
        'This backup was made by a newer version of BracketUp. Update the app to import it.',
      );
    }
    final list = json['tournaments'];
    if (list is! List) {
      throw const BackupFormatException('The backup file is damaged.');
    }
    return TournamentBackup._([
      for (var i = 0; i < list.length; i++) _tournament(list[i], i + 1),
    ]);
  }

  static BackupTournament _tournament(Object? entry, int position) {
    Never damaged(String reason) => throw BackupFormatException(
      'The backup file is damaged (competition $position: $reason).',
    );
    if (entry is! Map<String, Object?>) damaged('not an object');
    for (final key in entry.keys) {
      if (!_tables.containsKey(key)) damaged('unknown section "$key"');
    }
    final tables = <String, List<Map<String, Object?>>>{};
    final ids = <String, Set<int>>{};
    for (final MapEntry(key: name, value: table) in _tables.entries) {
      final rows = entry[name] ?? const [];
      if (rows is! List) damaged('"$name" is not a list');
      final parsed = <Map<String, Object?>>[];
      for (final row in rows) {
        if (row is! Map<String, Object?>) damaged('a "$name" row is invalid');
        for (final MapEntry(:key, :value) in row.entries) {
          if (!table.keys.contains(key)) damaged('unknown column $name.$key');
          if (value != null && value is! int && value is! String) {
            damaged('$name.$key has an invalid value');
          }
        }
        if (table.id) {
          final id = row['id'];
          if (id is! int || !(ids[name] ??= {}).add(id)) {
            damaged('$name has a missing or repeated id');
          }
        }
        for (final MapEntry(key: column, value: target) in table.refs.entries) {
          if (!(ids[target]?.contains(row[column]) ?? false)) {
            damaged('$name.$column refers to a missing row');
          }
        }
        parsed.add(Map.of(row));
      }
      tables[name] = parsed;
    }
    if (tables['tournaments']!.length != 1) damaged('no competition details');
    final row = tables['tournaments']!.single;
    final name = row['name'];
    if (name is! String || name.trim().isEmpty || name.trim().length > 60) {
      damaged('the name must have 1–60 characters');
    }
    if (row['game'] is! String || (row['game'] as String).trim().isEmpty) {
      damaged('the game is missing');
    }
    if (!_formats.contains(row['format'])) damaged('unknown format');
    for (final key in ['win_points', 'draw_points', 'loss_points']) {
      final points = int.tryParse('${row[key]}');
      if (row[key] is! String || points == null || points < 0) {
        damaged('invalid points');
      }
    }
    final chess = row['game'] == 'Chess';
    if (chess && tables['chess_settings']!.length != 1) {
      damaged('chess settings are missing');
    }
    if (!chess &&
        _tables.keys.any(
          (t) => t.startsWith('chess_') && tables[t]!.isNotEmpty,
        )) {
      damaged('chess data in a non-chess competition');
    }
    return BackupTournament._(tables);
  }

  /// Inserts [tournament] with new ids. Runs inside the caller's transaction;
  /// constraint failures abort the whole import.
  static Future<int> insert(
    DatabaseExecutor tx,
    BackupTournament tournament, {
    String? name,
  }) async {
    final newIds = <String, Map<int, int>>{};
    late int tournamentId;
    for (final MapEntry(key: table, value: spec) in _tables.entries) {
      for (final row in tournament.tables[table]!) {
        final values = <String, Object?>{
          for (final column in spec.columns)
            if (row.containsKey(column)) column: row[column],
          for (final MapEntry(key: column, value: target) in spec.refs.entries)
            column: newIds[target]![row[column]],
          if (table != 'tournaments') 'tournament_id': tournamentId,
        };
        if (table == 'tournaments' && name != null) values['name'] = name;
        final id = await tx.insert(table, values);
        if (table == 'tournaments') tournamentId = id;
        if (spec.id) (newIds[table] ??= {})[row['id'] as int] = id;
      }
    }
    return tournamentId;
  }
}
