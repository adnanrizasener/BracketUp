import 'dart:convert';

import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../features/chess/domain/chess_settings.dart';
import 'database_factory.dart';

/// One application-owned connection. SQLite user_version tracks schema upgrades.
class TournamentDatabase {
  TournamentDatabase({DatabaseFactory? factory, this.databasePath})
    : _factoryOverride = factory;

  static const schemaVersion = 4;
  final DatabaseFactory? _factoryOverride;
  DatabaseFactory get _factory => _factoryOverride ?? platformDatabaseFactory;
  final String? databasePath;
  Future<Database>? _opening;

  Future<Database> get database => _opening ??= _open();

  Future<Database> _open() async {
    try {
      final location =
          databasePath ??
          path.join(await _factory.getDatabasesPath(), 'bracketup.db');
      return await _factory.openDatabase(
        location,
        options: OpenDatabaseOptions(
          version: schemaVersion,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
          onUpgrade: (db, oldVersion, newVersion) async {
            if (oldVersion < 2) await _createVersion2(db);
            if (oldVersion < 3) await _createVersion3(db);
            if (oldVersion < 4) await _createVersion4(db);
          },
          onCreate: (db, version) async {
            await db.execute('''CREATE TABLE tournaments (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            game TEXT NOT NULL,
            format TEXT NOT NULL,
            team_size INTEGER NOT NULL,
            players TEXT NOT NULL,
            finished INTEGER NOT NULL DEFAULT 0 CHECK (finished IN (0, 1)),
            winner_only INTEGER NOT NULL CHECK (winner_only IN (0, 1)),
            show_stats INTEGER NOT NULL CHECK (show_stats IN (0, 1)),
            win_points TEXT NOT NULL,
            draw_points TEXT NOT NULL,
            loss_points TEXT NOT NULL
          )''');
            await _createVersion2(db);
            await _createVersion3(db);
            await _createVersion4(db);
          },
        ),
      );
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  // sqflite wraps onCreate/onUpgrade in a transaction. Any failure rolls back
  // both schema changes and the migration, preserving the version 1 database.
  static Future<void> _createVersion2(Database db) async {
    await db.execute('''CREATE TABLE players (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      tournament_id INTEGER NOT NULL REFERENCES tournaments(id) ON DELETE CASCADE,
      name TEXT NOT NULL CHECK(length(trim(name)) > 0),
      name_key TEXT NOT NULL,
      UNIQUE(tournament_id, name_key), UNIQUE(id, tournament_id)
    )''');
    await db.execute('''CREATE TABLE matches (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      tournament_id INTEGER NOT NULL REFERENCES tournaments(id) ON DELETE CASCADE,
      status TEXT NOT NULL CHECK(status IN ('scheduled', 'completed')),
      played_at TEXT NOT NULL,
      home_club TEXT NOT NULL DEFAULT '', away_club TEXT NOT NULL DEFAULT '',
      UNIQUE(id, tournament_id)
    )''');
    await db.execute('''CREATE TABLE match_participants (
      match_id INTEGER NOT NULL,
      tournament_id INTEGER NOT NULL,
      player_id INTEGER NOT NULL,
      side INTEGER NOT NULL CHECK(side IN (0, 1)),
      position INTEGER NOT NULL CHECK(position >= 0),
      PRIMARY KEY(match_id, player_id), UNIQUE(match_id, side, position),
      FOREIGN KEY(match_id, tournament_id) REFERENCES matches(id, tournament_id) ON DELETE CASCADE,
      FOREIGN KEY(player_id, tournament_id) REFERENCES players(id, tournament_id)
    )''');
    await db.execute('''CREATE TABLE match_results (
      match_id INTEGER PRIMARY KEY,
      tournament_id INTEGER NOT NULL,
      home_score INTEGER, away_score INTEGER,
      winner_side INTEGER CHECK(winner_side IN (0, 1)),
      FOREIGN KEY(match_id, tournament_id) REFERENCES matches(id, tournament_id) ON DELETE CASCADE,
      CHECK((home_score IS NOT NULL AND away_score IS NOT NULL
        AND home_score >= 0 AND away_score >= 0 AND winner_side IS NULL)
        OR (home_score IS NULL AND away_score IS NULL AND winner_side IS NOT NULL))
    )''');
    await db.execute(
      'CREATE INDEX matches_history ON matches(tournament_id, played_at DESC, id DESC)',
    );
    await db.execute(
      'CREATE INDEX participants_player ON match_participants(player_id, tournament_id)',
    );
    for (final tournament in await db.query(
      'tournaments',
      columns: ['id', 'players'],
    )) {
      final names = (jsonDecode(tournament['players'] as String) as List)
          .cast<String>();
      for (final name in names) {
        // V1 UI already validates unique, nonempty names. Keep spelling intact.
        await db.insert('players', {
          'tournament_id': tournament['id'],
          'name': name,
          'name_key': name.trim().toLowerCase(),
        });
      }
    }
  }

  // Additive migration: legacy matches keep NULL round/slot and all IDs/results.
  static Future<void> _createVersion3(Database db) async {
    await db.execute(
      'ALTER TABLE matches ADD COLUMN round_number INTEGER CHECK(round_number > 0)',
    );
    await db.execute(
      'ALTER TABLE matches ADD COLUMN fixture_slot INTEGER CHECK(fixture_slot >= 0)',
    );
    await db.execute(
      'ALTER TABLE matches ADD COLUMN is_bye INTEGER NOT NULL DEFAULT 0 CHECK(is_bye IN (0, 1))',
    );
    await db.execute(
      'CREATE UNIQUE INDEX fixture_position ON matches(tournament_id, round_number, fixture_slot)',
    );
  }

  // Additive chess migration. Existing tables and rows are untouched apart
  // from the new nullable players.elo column. Existing chess tournaments get
  // default settings so they can continue with the Swiss engine.
  static Future<void> _createVersion4(Database db) async {
    await db.execute(
      'ALTER TABLE players ADD COLUMN elo INTEGER CHECK(elo IS NULL OR (elo BETWEEN 100 AND 3500))',
    );
    await db.execute('''CREATE TABLE chess_settings (
      tournament_id INTEGER PRIMARY KEY REFERENCES tournaments(id) ON DELETE CASCADE,
      rounds INTEGER NOT NULL CHECK(rounds BETWEEN 1 AND 32),
      pairing_mode TEXT NOT NULL CHECK(pairing_mode IN ('elo', 'random')),
      tie_breaks TEXT NOT NULL,
      draw_seed INTEGER NOT NULL,
      revision INTEGER NOT NULL DEFAULT 0 CHECK(revision >= 0)
    )''');
    await db.execute('''CREATE TABLE chess_rounds (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      tournament_id INTEGER NOT NULL REFERENCES tournaments(id) ON DELETE CASCADE,
      number INTEGER NOT NULL CHECK(number > 0),
      created_at TEXT NOT NULL,
      UNIQUE(tournament_id, number), UNIQUE(id, tournament_id)
    )''');
    // Board rows keep the colour history: white_id / black_id per round.
    await db.execute('''CREATE TABLE chess_boards (
      round_id INTEGER NOT NULL,
      tournament_id INTEGER NOT NULL,
      board INTEGER NOT NULL CHECK(board > 0),
      white_id INTEGER NOT NULL,
      black_id INTEGER NOT NULL,
      result TEXT CHECK(result IS NULL OR result IN ('1-0', '1/2-1/2', '0-1')),
      PRIMARY KEY(round_id, board),
      UNIQUE(round_id, white_id), UNIQUE(round_id, black_id),
      CHECK(white_id <> black_id),
      FOREIGN KEY(round_id, tournament_id) REFERENCES chess_rounds(id, tournament_id) ON DELETE CASCADE,
      FOREIGN KEY(white_id, tournament_id) REFERENCES players(id, tournament_id),
      FOREIGN KEY(black_id, tournament_id) REFERENCES players(id, tournament_id)
    )''');
    // At most one bye per round; awarded points are stored in half points.
    await db.execute('''CREATE TABLE chess_byes (
      round_id INTEGER PRIMARY KEY,
      tournament_id INTEGER NOT NULL,
      board INTEGER NOT NULL CHECK(board > 0),
      player_id INTEGER NOT NULL,
      awarded_half_points INTEGER NOT NULL DEFAULT 2 CHECK(awarded_half_points >= 0),
      FOREIGN KEY(round_id, tournament_id) REFERENCES chess_rounds(id, tournament_id) ON DELETE CASCADE,
      FOREIGN KEY(player_id, tournament_id) REFERENCES players(id, tournament_id)
    )''');
    await db.execute(
      'CREATE INDEX chess_byes_player ON chess_byes(tournament_id, player_id)',
    );
    for (final row in await db.rawQuery(
      '''SELECT t.id, COUNT(p.id) AS players FROM tournaments t
      LEFT JOIN players p ON p.tournament_id = t.id
      WHERE t.game = 'Chess' GROUP BY t.id''',
    )) {
      await db.insert('chess_settings', {
        'tournament_id': row['id'],
        'rounds': ChessSettings.suggestedRounds(row['players'] as int),
        'pairing_mode': 'random',
        'tie_breaks': ChessSettings.encodeTieBreaks(
          ChessSettings.defaultTieBreaks,
        ),
        // Deterministic for migrated rows; new tournaments draw a random seed.
        'draw_seed': row['id'],
      });
    }
  }

  Future<void> close() async {
    final opening = _opening;
    _opening = null;
    if (opening != null) await (await opening).close();
  }
}
