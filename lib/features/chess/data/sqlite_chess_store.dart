import 'package:sqflite/sqflite.dart';

import '../../../data/chess_integration.dart';
import '../../../data/tournament_database.dart';
import '../domain/chess_round_validation.dart';

/// SQLite implementation of [ChessRoundStore].
///
/// Every write runs in one transaction, re-validates the stored state and
/// checks `expectedRevision`. A stale or repeated request (for example a
/// double tap on "Generate Next Round") is rejected instead of creating a
/// duplicate round. Saved pairings are never recomputed on reopen.
class SqliteChessStore implements ChessRoundStore {
  SqliteChessStore(this.database);
  final TournamentDatabase database;

  Future<T> _write<T>(Future<T> Function(Transaction tx) action) async {
    final db = await database.database;
    try {
      return await db.transaction(action);
    } on ChessStoreException {
      rethrow;
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw const ChessStoreException(
          'This round was already saved. The latest data has been reloaded.',
          conflict: true,
        );
      }
      throw const ChessStoreException(
        'Could not save chess data. Please try again.',
      );
    }
  }

  @override
  Future<ChessTournamentInput> load(int tournamentId) async {
    final db = await database.database;
    try {
      return await db.transaction((tx) => read(tx, tournamentId));
    } on ChessStoreException {
      rethrow;
    } on DatabaseException {
      throw const ChessStoreException(
        'Could not load chess data. Please try again.',
      );
    }
  }

  /// Reads the full chess state inside an existing transaction.
  static Future<ChessTournamentInput> read(
    DatabaseExecutor tx,
    int tournamentId,
  ) async {
    final tournaments = await tx.query(
      'tournaments',
      where: 'id = ?',
      whereArgs: [tournamentId],
    );
    if (tournaments.isEmpty || tournaments.single['game'] != 'Chess') {
      throw const ChessStoreException('Chess tournament no longer exists.');
    }
    final settingsRows = await tx.query(
      'chess_settings',
      where: 'tournament_id = ?',
      whereArgs: [tournamentId],
    );
    if (settingsRows.isEmpty) {
      throw const ChessStoreException('Chess settings are missing.');
    }
    final row = settingsRows.single;
    final players = [
      for (final player in await tx.query(
        'players',
        where: 'tournament_id = ?',
        whereArgs: [tournamentId],
        orderBy: 'id ASC',
      ))
        ChessPlayer(
          id: player['id'] as int,
          name: player['name'] as String,
          elo: player['elo'] as int?,
        ),
    ];
    final roundRows = await tx.query(
      'chess_rounds',
      where: 'tournament_id = ?',
      whereArgs: [tournamentId],
      orderBy: 'number ASC',
    );
    final boardRows = await tx.query(
      'chess_boards',
      where: 'tournament_id = ?',
      whereArgs: [tournamentId],
      orderBy: 'board ASC',
    );
    final byeRows = await tx.query(
      'chess_byes',
      where: 'tournament_id = ?',
      whereArgs: [tournamentId],
    );
    final rounds = [
      for (final round in roundRows)
        ChessRoundData(
          number: round['number'] as int,
          boards: [
            for (final board in boardRows.where(
              (b) => b['round_id'] == round['id'],
            ))
              ChessBoardData(
                board: board['board'] as int,
                whitePlayerId: board['white_id'] as int,
                blackPlayerId: board['black_id'] as int,
                outcome: ChessOutcomeLabel.parse(board['result'] as String?),
              ),
            for (final bye in byeRows.where(
              (b) => b['round_id'] == round['id'],
            ))
              ChessBoardData(
                board: bye['board'] as int,
                whitePlayerId: bye['player_id'] as int,
                outcome: ChessOutcome.bye,
              ),
          ]..sort((a, b) => a.board.compareTo(b.board)),
        ),
    ];
    return ChessTournamentInput(
      tournamentId: tournamentId,
      players: players,
      rounds: rounds,
      settings: ChessSettings(
        rounds: row['rounds'] as int,
        pairingMode: row['pairing_mode'] == 'elo'
            ? ChessPairingMode.elo
            : ChessPairingMode.random,
        tieBreaks: ChessSettings.decodeTieBreaks(row['tie_breaks'] as String),
        drawSeed: row['draw_seed'] as int,
      ),
      revision: row['revision'] as int,
      finished: tournaments.single['finished'] == 1,
    );
  }

  static Future<ChessTournamentInput> _checked(
    Transaction tx,
    int tournamentId,
    int expectedRevision,
  ) async {
    final state = await read(tx, tournamentId);
    if (state.finished) {
      throw const ChessStoreException(
        'This tournament is completed. Results are read-only.',
      );
    }
    if (state.revision != expectedRevision) {
      throw const ChessStoreException(
        'The tournament changed since it was opened. The latest data has been reloaded.',
        conflict: true,
      );
    }
    return state;
  }

  @override
  Future<void> saveRound(
    int tournamentId,
    ChessRoundData round, {
    required int expectedRevision,
  }) => _write((tx) async {
    final state = await _checked(tx, tournamentId, expectedRevision);
    final error = ChessRoundValidation.newRound(state, round);
    if (error != null) throw ChessStoreException(error);
    final roundId = await tx.insert('chess_rounds', {
      'tournament_id': tournamentId,
      'number': round.number,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
    for (final board in round.boards) {
      if (board.isBye) {
        await tx.insert('chess_byes', {
          'round_id': roundId,
          'tournament_id': tournamentId,
          'board': board.board,
          'player_id': board.whitePlayerId,
          'awarded_half_points': 2,
        });
      } else {
        await tx.insert('chess_boards', {
          'round_id': roundId,
          'tournament_id': tournamentId,
          'board': board.board,
          'white_id': board.whitePlayerId,
          'black_id': board.blackPlayerId,
          'result': null,
        });
      }
    }
    await bumpRevision(tx, tournamentId);
  });

  @override
  Future<void> saveResults(
    int tournamentId,
    int roundNumber,
    Map<int, ChessOutcome?> results, {
    required int expectedRevision,
  }) => _write((tx) async {
    final state = await _checked(tx, tournamentId, expectedRevision);
    final error = ChessRoundValidation.results(state, roundNumber, results);
    if (error != null) throw ChessStoreException(error);
    final round = await tx.query(
      'chess_rounds',
      columns: ['id'],
      where: 'tournament_id = ? AND number = ?',
      whereArgs: [tournamentId, roundNumber],
    );
    for (final entry in results.entries) {
      final count = await tx.update(
        'chess_boards',
        {'result': entry.value?.code},
        where: 'round_id = ? AND board = ?',
        whereArgs: [round.single['id'], entry.key],
      );
      if (count != 1) {
        throw ChessStoreException('Board ${entry.key} no longer exists.');
      }
    }
    await bumpRevision(tx, tournamentId);
  });

  @override
  Future<void> saveSettings(
    int tournamentId,
    ChessSettings settings, {
    required int expectedRevision,
  }) => _write((tx) async {
    final state = await _checked(tx, tournamentId, expectedRevision);
    final error = settingsChangeError(state, settings);
    if (error != null) throw ChessStoreException(error);
    await tx.update(
      'chess_settings',
      _settingsRow(settings),
      where: 'tournament_id = ?',
      whereArgs: [tournamentId],
    );
    await bumpRevision(tx, tournamentId);
  });

  @override
  Future<void> setElo(
    int tournamentId,
    int playerId,
    int? elo, {
    required int expectedRevision,
  }) => _write((tx) async {
    final state = await _checked(tx, tournamentId, expectedRevision);
    final error = eloChangeError(state, elo);
    if (error != null) throw ChessStoreException(error);
    final count = await tx.update(
      'players',
      {'elo': elo},
      where: 'id = ? AND tournament_id = ?',
      whereArgs: [playerId, tournamentId],
    );
    if (count != 1) throw const ChessStoreException('Player no longer exists.');
    await bumpRevision(tx, tournamentId);
  });

  /// Shared by every store: which settings may change once play has started.
  static String? settingsChangeError(
    ChessTournamentInput state,
    ChessSettings next,
  ) {
    final errors = next.validate(
      state.players.length < ChessSettings.minPlayers
          ? ChessSettings.minPlayers
          : state.players.length,
      playedRounds: state.rounds.length,
    );
    if (errors.isNotEmpty) return errors.first;
    if (state.rounds.isNotEmpty &&
        (next.pairingMode != state.settings.pairingMode ||
            next.drawSeed != state.settings.drawSeed)) {
      return 'The starting order is locked after round 1 has been generated.';
    }
    return null;
  }

  static String? eloChangeError(ChessTournamentInput state, int? elo) {
    if (state.rounds.isNotEmpty) {
      return 'Elo ratings are locked after round 1 has been generated.';
    }
    return ChessSettings.validateElo(elo);
  }

  static Map<String, Object?> _settingsRow(ChessSettings settings) => {
    'rounds': settings.rounds,
    'pairing_mode': settings.pairingMode.name,
    'tie_breaks': ChessSettings.encodeTieBreaks(settings.tieBreaks),
    'draw_seed': settings.drawSeed,
  };

  /// Used by the tournament repository inside its creation transaction.
  static Future<void> insertSettings(
    DatabaseExecutor tx,
    int tournamentId,
    ChessSettings settings, {
    required int playerCount,
  }) async {
    final errors = settings.validate(playerCount);
    if (errors.isNotEmpty) throw ArgumentError(errors.first);
    await tx.insert('chess_settings', {
      'tournament_id': tournamentId,
      ..._settingsRow(settings),
      'revision': 0,
    });
  }

  static Future<void> bumpRevision(
    DatabaseExecutor tx,
    int tournamentId,
  ) => tx.rawUpdate(
    'UPDATE chess_settings SET revision = revision + 1 WHERE tournament_id = ?',
    [tournamentId],
  );

  static Future<bool> hasRounds(DatabaseExecutor tx, int tournamentId) async =>
      (await tx.query(
        'chess_rounds',
        columns: ['id'],
        where: 'tournament_id = ?',
        whereArgs: [tournamentId],
        limit: 1,
      )).isNotEmpty;

  static Future<bool> hasPendingResults(
    DatabaseExecutor tx,
    int tournamentId,
  ) async => (await tx.query(
    'chess_boards',
    columns: ['board'],
    where: 'tournament_id = ? AND result IS NULL',
    whereArgs: [tournamentId],
    limit: 1,
  )).isNotEmpty;
}
