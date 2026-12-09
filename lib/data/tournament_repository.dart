import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';

import '../features/chess/data/sqlite_chess_store.dart';
import '../features/chess/domain/chess_round_validation.dart';
import '../features/chess/domain/chess_settings.dart';

import 'tournament.dart';
import 'tournament_backup.dart';
import 'fixture_schedule.dart';
import 'tournament_database.dart';

export 'tournament_backup.dart';

class TournamentStorageException implements Exception {
  const TournamentStorageException(this.operation, this.cause);
  final String operation;
  final Object cause;
  @override
  String toString() => 'Tournament storage failed: $operation';
}

class TournamentRepository {
  TournamentRepository(this.database);
  final TournamentDatabase database;

  Future<T> _run<T>(String operation, Future<T> Function() action) async {
    try {
      return await action();
    } catch (error) {
      throw TournamentStorageException(operation, error);
    }
  }

  Future<void> create(CompetitionPreview tournament) =>
      _run('create', () async {
        if (tournament.id != null) throw StateError('Tournament already saved');
        final db = await database.database;
        final saved = await db.transaction((tx) async {
          final id = await tx.insert('tournaments', tournament.toMap());
          for (final name in tournament.players) {
            await _insertPlayer(
              tx,
              id,
              name,
              elo: tournament.chess ? tournament.initialElo[name] : null,
            );
          }
          if (tournament.chess) {
            // Settings are written in the same transaction as the roster.
            final settings =
                tournament.chessSettings ??
                ChessSettings(
                  rounds: ChessSettings.suggestedRounds(
                    tournament.players.length,
                  ),
                  drawSeed: math.Random().nextInt(1 << 31),
                );
            await SqliteChessStore.insertSettings(
              tx,
              id,
              settings,
              playerCount: tournament.players.length,
            );
            tournament.chessSettings = settings;
          }
          return (id, await _players(tx, id));
        });
        tournament.id = saved.$1;
        tournament.replacePlayers(saved.$2);
      });

  Future<List<CompetitionPreview>> readAll() => _run('read', () async {
    final db = await database.database;
    return db.transaction((tx) async {
      final result = <CompetitionPreview>[];
      for (final row in await tx.query('tournaments', orderBy: 'id ASC')) {
        result.add(await _hydrate(tx, row));
      }
      return result;
    });
  });

  Future<CompetitionPreview?> read(int id) => _run('read', () async {
    final db = await database.database;
    return db.transaction((tx) async {
      final rows = await tx.query(
        'tournaments',
        where: 'id = ?',
        whereArgs: [id],
      );
      return rows.isEmpty ? null : await _hydrate(tx, rows.single);
    });
  });

  Future<CompetitionPreview> _hydrate(
    DatabaseExecutor tx,
    Map<String, Object?> row,
  ) async {
    final tournament = CompetitionPreview.fromMap(row);
    tournament.replacePlayers(await _players(tx, tournament.id!));
    tournament.matches.addAll(await _history(tx, tournament.id!));
    return tournament;
  }

  Future<void> update(CompetitionPreview tournament) =>
      _run('update', () async {
        if (tournament.id == null) throw StateError('Tournament is not saved');
        final db = await database.database;
        await db.transaction((tx) async {
          final stored = await _editable(tx, tournament.id!);
          if (tournament.name.trim().isEmpty ||
              tournament.name.trim().length > 60) {
            throw ArgumentError('Enter a competition name of 1–60 characters.');
          }
          final fields = tournament.toMap()..remove('players');
          for (final key in ['win_points', 'draw_points', 'loss_points']) {
            final value = int.tryParse(fields[key] as String);
            if (value == null || value < 0 || value > 1000000) {
              throw ArgumentError(
                'Points must be whole numbers from 0 to 1000000.',
              );
            }
          }
          // Structural properties are fixed by the creation flow.
          for (final key in ['game', 'format', 'team_size']) {
            if (fields[key] != stored[key]) {
              throw StateError('Game, format and team size cannot be changed.');
            }
          }
          final history = await _history(tx, tournament.id!);
          if (history.isNotEmpty) {
            for (final key in [
              'winner_only',
              'win_points',
              'draw_points',
              'loss_points',
            ]) {
              if (fields[key] != stored[key]) {
                throw StateError(
                  'Rules and scoring are locked after the first match. Existing results must retain their original rules.',
                );
              }
            }
          }
          if (tournament.finished &&
              history.any((m) => m.status == 'scheduled')) {
            throw StateError(
              'Complete scheduled matches before finishing. Manual scheduled matches may also be deleted.',
            );
          }
          if (tournament.finished &&
              stored['game'] == 'Chess' &&
              await SqliteChessStore.hasPendingResults(tx, tournament.id!)) {
            throw StateError(
              'Enter every result of the current round before finishing.',
            );
          }
          if (tournament.finished &&
              tournament.format == 'Knockout' &&
              history.any((m) => m.fixture) &&
              !_bracketComplete(history)) {
            throw StateError(
              'Advance and complete the knockout final before finishing.',
            );
          }
          fields['name'] = tournament.name.trim();
          await tx.update(
            'tournaments',
            fields,
            where: 'id = ?',
            whereArgs: [tournament.id],
          );
        });
      });

  Future<void> delete(int id, {bool activeOnly = false}) =>
      _delete(id, finished: activeOnly ? false : null);

  Future<void> deleteArchived(int id) => _delete(id, finished: true);

  Future<void> _delete(int id, {required bool? finished}) =>
      _run('delete', () async {
        final db = await database.database;
        await db.transaction((tx) async {
          final count = await _deleteRows(tx, id, finished: finished);
          if (finished != null && count != 1) {
            throw StateError('Tournament is missing or its status has changed');
          }
        });
      });

  static Future<int> _deleteRows(
    DatabaseExecutor tx,
    int id, {
    bool? finished,
  }) async {
    // Remove player references before the tournament cascades to its roster.
    await tx.delete('matches', where: 'tournament_id = ?', whereArgs: [id]);
    return tx.delete(
      'tournaments',
      where: finished == null ? 'id = ?' : 'id = ? AND finished = ?',
      whereArgs: [id, if (finished != null) finished ? 1 : 0],
    );
  }

  /// Every tournament as backup JSON data (see [TournamentBackup]).
  Future<Map<String, Object?>> exportBackup() => _run('export', () async {
    final db = await database.database;
    return db.transaction(TournamentBackup.export);
  });

  /// Imports [backup] in one transaction: either every tournament is written
  /// (and the replaced ones removed) or nothing changes. A tournament that
  /// matches an existing one (see [tournamentIdentity]) follows its entry in
  /// [choices], by index in the backup; without one it is skipped.
  Future<BackupImportResult> importBackup(
    TournamentBackup backup,
    Map<int, BackupConflictChoice> choices,
  ) => _run('import', () async {
    final db = await database.database;
    return db.transaction((tx) async {
      final existing = <String, List<int>>{};
      for (final row in await tx.query('tournaments')) {
        final key = tournamentIdentity(
          row['name'] as String,
          row['game'] as String,
          row['format'] as String,
        );
        (existing[key] ??= []).add(row['id'] as int);
      }
      final replaced = <int>{};
      final added = <(int, BackupTournament)>[];
      var skipped = 0;
      for (var i = 0; i < backup.tournaments.length; i++) {
        final tournament = backup.tournaments[i];
        final matches = existing[tournament.identity] ?? const <int>[];
        final choice = matches.isEmpty
            ? null
            : choices[i] ?? BackupConflictChoice.skip;
        if (choice == BackupConflictChoice.skip) {
          skipped++;
          continue;
        }
        if (choice == BackupConflictChoice.replace) {
          for (final id in matches) {
            if (replaced.add(id)) await _deleteRows(tx, id);
          }
        }
        final name = choice == BackupConflictChoice.keepBoth
            ? _importedName(tournament.name)
            : null;
        added.add((
          await TournamentBackup.insert(tx, tournament, name: name),
          tournament,
        ));
      }
      // Read every new tournament back the way the app will, so data the
      // screens cannot use is rejected now instead of failing later.
      for (final (id, tournament) in added) {
        final rows = await tx.query(
          'tournaments',
          where: 'id = ?',
          whereArgs: [id],
        );
        try {
          await _hydrate(tx, rows.single);
        } on Object {
          throw BackupFormatException(
            'The backup file is damaged ("${tournament.name}" cannot be read).',
          );
        }
        if (tournament.game == 'Chess') {
          final state = await SqliteChessStore.read(tx, id);
          final error = ChessRoundValidation.history([
            for (final player in state.players) player.id,
          ], state.rounds);
          if (error != null) {
            throw BackupFormatException(
              'The backup file is damaged ("${tournament.name}": $error)',
            );
          }
        }
      }
      return BackupImportResult(
        imported: added.length,
        skipped: skipped,
        replaced: replaced.length,
      );
    });
  });

  static String _importedName(String name) {
    const suffix = ' (imported)';
    final base = name.trim();
    return base.length + suffix.length <= 60
        ? '$base$suffix'
        : '${base.substring(0, 60 - suffix.length).trimRight()}$suffix';
  }

  Future<List<TournamentPlayer>> _players(
    DatabaseExecutor tx,
    int tournamentId,
  ) async => (await tx.query(
    'players',
    where: 'tournament_id = ?',
    whereArgs: [tournamentId],
    orderBy: 'id ASC',
  )).map(TournamentPlayer.fromMap).toList();

  Future<Map<String, Object?>> _editable(
    DatabaseExecutor tx,
    int tournamentId,
  ) async {
    final rows = await tx.query(
      'tournaments',
      where: 'id = ?',
      whereArgs: [tournamentId],
    );
    if (rows.isEmpty) throw StateError('Tournament no longer exists');
    if (rows.single['finished'] == 1) {
      throw StateError('Tournament is completed');
    }
    return rows.single;
  }

  Future<int> _insertPlayer(
    DatabaseExecutor tx,
    int tournamentId,
    String name, {
    int? elo,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 40) {
      throw ArgumentError('Invalid player name');
    }
    final eloError = ChessSettings.validateElo(elo);
    if (eloError != null) throw ArgumentError(eloError);
    if ((await _players(tx, tournamentId)).length >= 32) {
      throw StateError('Maximum 32 players');
    }
    return tx.insert('players', {
      'tournament_id': tournamentId,
      'name': trimmed,
      'name_key': trimmed.toLowerCase(),
      'elo': elo,
    });
  }

  Future<TournamentPlayer> addPlayer(int tournamentId, String name) =>
      _addPlayer(tournamentId, name, null);

  /// Adds a chess player with an optional seeding rating.
  Future<TournamentPlayer> addChessPlayer(
    int tournamentId,
    String name,
    int? elo,
  ) => _addPlayer(tournamentId, name, elo);

  /// [elo] is only stored for chess tournaments (optional seeding rating).
  Future<TournamentPlayer> _addPlayer(
    int tournamentId,
    String name,
    int? elo,
  ) => _run('add player', () async {
    final db = await database.database;
    return db.transaction((tx) async {
      final tournament = await _editable(tx, tournamentId);
      await _unlockedRoster(tx, tournamentId);
      final chess = tournament['game'] == 'Chess';
      final id = await _insertPlayer(
        tx,
        tournamentId,
        name,
        elo: chess ? elo : null,
      );
      if (chess) await SqliteChessStore.bumpRevision(tx, tournamentId);
      return TournamentPlayer(
        id: id,
        tournamentId: tournamentId,
        name: name.trim(),
        elo: chess ? elo : null,
      );
    });
  });

  Future<void> renamePlayer(int tournamentId, int playerId, String name) =>
      _run('rename player', () async {
        final db = await database.database;
        await db.transaction((tx) async {
          await _editable(tx, tournamentId);
          final trimmed = name.trim();
          if (trimmed.isEmpty || trimmed.length > 40) {
            throw ArgumentError('Invalid player name');
          }
          final count = await tx.update(
            'players',
            {'name': trimmed, 'name_key': trimmed.toLowerCase()},
            where: 'id = ? AND tournament_id = ?',
            whereArgs: [playerId, tournamentId],
          );
          if (count != 1) throw StateError('Player no longer exists');
        });
      });

  // Referenced players cannot be removed: their IDs are part of match history.
  Future<void> removePlayer(int tournamentId, int playerId) =>
      _run('remove player', () async {
        final db = await database.database;
        await db.transaction((tx) async {
          await _editable(tx, tournamentId);
          await _unlockedRoster(tx, tournamentId);
          final count = await tx.delete(
            'players',
            where: 'id = ? AND tournament_id = ?',
            whereArgs: [playerId, tournamentId],
          );
          if (count != 1) throw StateError('Player no longer exists');
        });
      });

  Future<List<MatchPreview>> loadHistory(int tournamentId) =>
      _run('history', () async {
        final db = await database.database;
        return db.transaction((tx) => _history(tx, tournamentId));
      });

  Future<List<MatchPreview>> _history(
    DatabaseExecutor tx,
    int tournamentId,
  ) async {
    final rows = await tx.rawQuery(
      '''SELECT m.*, r.home_score, r.away_score, r.winner_side
      FROM matches m LEFT JOIN match_results r ON r.match_id = m.id
      WHERE m.tournament_id = ? ORDER BY m.round_number IS NULL, m.round_number ASC, m.fixture_slot ASC, m.played_at DESC, m.id DESC''',
      [tournamentId],
    );
    final players = {
      for (final player in await _players(tx, tournamentId))
        player.id: player.name,
    };
    final participants = await tx.query(
      'match_participants',
      where: 'tournament_id = ?',
      whereArgs: [tournamentId],
      orderBy: 'side, position',
    );
    return rows.map((row) {
      final sides = <List<int>>[[], []];
      for (final participant in participants.where(
        (p) => p['match_id'] == row['id'],
      )) {
        sides[participant['side'] as int].add(participant['player_id'] as int);
      }
      return MatchPreview(
        id: row['id'] as int,
        home: sides[0].map((id) => players[id]!).join(' + '),
        away: sides[1].map((id) => players[id]!).join(' + '),
        homePlayerIds: sides[0],
        awayPlayerIds: sides[1],
        homeScore: row['home_score'] as int?,
        awayScore: row['away_score'] as int?,
        winnerSide: row['winner_side'] as int?,
        status: row['is_bye'] == 1 ? 'bye' : row['status'] as String,
        roundNumber: row['round_number'] as int?,
        fixtureSlot: row['fixture_slot'] as int?,
        date: row['played_at'] as String,
        homeClub: row['home_club'] as String,
        awayClub: row['away_club'] as String,
      );
    }).toList();
  }

  Future<MatchPreview> saveMatch(int tournamentId, MatchPreview match) =>
      _run('save match', () async {
        final db = await database.database;
        return db.transaction((tx) async {
          final tournament = await _editable(tx, tournamentId);
          if (tournament['game'] == 'Chess') {
            throw StateError('Chess rounds are managed separately');
          }
          final history = await _history(tx, tournamentId);
          final original = history.where((m) => m.id == match.id).firstOrNull;
          if (history.any((m) => m.fixture) && match.id == null) {
            throw StateError(
              'Use the scheduled fixtures instead of adding manual matches.',
            );
          }
          if (original?.fixture == true) {
            if (original!.status == 'bye') {
              throw StateError('Byes cannot be edited.');
            }
            if (!_sameIds(original.homePlayerIds, match.homePlayerIds) ||
                !_sameIds(original.awayPlayerIds, match.awayPlayerIds)) {
              throw StateError('Fixture participants cannot be changed.');
            }
            if (tournament['format'] == 'Knockout' &&
                history.any((m) => m.roundNumber! > original.roundNumber!) &&
                (match.status != 'completed' ||
                    _winner(original) != _winner(match))) {
              throw StateError(
                'This winner has already advanced. Changing it would invalidate later rounds and their results.',
              );
            }
          }
          final ids = [...match.homePlayerIds, ...match.awayPlayerIds];
          final teamSize = tournament['team_size'] as int;
          final validIds = (await _players(
            tx,
            tournamentId,
          )).map((p) => p.id).toSet();
          if (match.homePlayerIds.length != teamSize ||
              match.awayPlayerIds.length != teamSize ||
              ids.toSet().length != ids.length ||
              !ids.every(validIds.contains)) {
            throw ArgumentError(
              'Select different players from this tournament for each position',
            );
          }
          if (DateTime.tryParse(match.date) == null) {
            throw ArgumentError('Invalid match date');
          }
          if (match.status != 'scheduled' && match.status != 'completed') {
            throw ArgumentError('Invalid match status');
          }
          if (match.status == 'scheduled') {
            if (match.homeScore != null ||
                match.awayScore != null ||
                match.winnerSide != null) {
              throw ArgumentError('Scheduled matches cannot have results');
            }
          } else if (tournament['winner_only'] == 1) {
            if ((match.winnerSide != 0 && match.winnerSide != 1) ||
                match.homeScore != null ||
                match.awayScore != null) {
              throw ArgumentError('Select a winner');
            }
          } else {
            if (match.homeScore == null ||
                match.awayScore == null ||
                match.homeScore! < 0 ||
                match.awayScore! < 0 ||
                match.winnerSide != null) {
              throw ArgumentError('Enter non-negative scores');
            }
            if (tournament['game'] == 'Basketball' &&
                match.homeScore == match.awayScore) {
              throw ArgumentError('Basketball cannot end in a draw');
            }
          }
          if (tournament['format'] == 'Knockout' &&
              match.status == 'completed' &&
              match.winnerSide == null &&
              match.homeScore == match.awayScore) {
            throw ArgumentError(
              'Knockout matches require a winner; draws cannot advance.',
            );
          }
          final fields = <String, Object?>{
            'tournament_id': tournamentId,
            'status': match.status,
            'played_at': DateTime.parse(match.date).toUtc().toIso8601String(),
            'home_club': match.homeClub,
            'away_club': match.awayClub,
          };
          int id;
          if (match.id == null) {
            id = await tx.insert('matches', fields);
          } else {
            id = match.id!;
            final count = await tx.update(
              'matches',
              fields,
              where: 'id = ? AND tournament_id = ?',
              whereArgs: [id, tournamentId],
            );
            if (count != 1) throw StateError('Match no longer exists');
            await tx.delete(
              'match_participants',
              where: 'match_id = ?',
              whereArgs: [id],
            );
            await tx.delete(
              'match_results',
              where: 'match_id = ?',
              whereArgs: [id],
            );
          }
          for (var side = 0; side < 2; side++) {
            final participants = side == 0
                ? match.homePlayerIds
                : match.awayPlayerIds;
            for (var position = 0; position < participants.length; position++) {
              await tx.insert('match_participants', {
                'match_id': id,
                'tournament_id': tournamentId,
                'player_id': participants[position],
                'side': side,
                'position': position,
              });
            }
          }
          if (match.status == 'completed') {
            await tx.insert('match_results', {
              'match_id': id,
              'tournament_id': tournamentId,
              'home_score': match.homeScore,
              'away_score': match.awayScore,
              'winner_side': match.winnerSide,
            });
          }
          return (await _history(
            tx,
            tournamentId,
          )).singleWhere((item) => item.id == id);
        });
      });

  static bool _sameIds(List<int> a, List<int> b) =>
      a.length == b.length &&
      List.generate(a.length, (i) => a[i] == b[i]).every((v) => v);

  static int? _winner(MatchPreview match) {
    if (match.status == 'bye') return 0;
    if (match.status != 'completed') return null;
    if (match.winnerSide != null) return match.winnerSide;
    if (match.homeScore == null ||
        match.awayScore == null ||
        match.homeScore == match.awayScore) {
      return null;
    }
    return match.homeScore! > match.awayScore! ? 0 : 1;
  }

  static bool _bracketComplete(List<MatchPreview> history) {
    final fixtures = history.where((m) => m.fixture).toList();
    if (fixtures.isEmpty) return false;
    final last = fixtures.last.roundNumber;
    final finals = fixtures.where((m) => m.roundNumber == last).toList();
    return finals.length == 1 &&
        finals.single.status == 'completed' &&
        _winner(finals.single) != null;
  }

  Future<void> _unlockedRoster(DatabaseExecutor tx, int tournamentId) async {
    if ((await _history(tx, tournamentId)).any((m) => m.fixture)) {
      throw StateError('The roster is locked after fixture generation.');
    }
    if (await SqliteChessStore.hasRounds(tx, tournamentId)) {
      throw StateError('The roster is locked after the first chess round.');
    }
  }

  Future<void> _insertFixtures(
    DatabaseExecutor tx,
    int tournamentId,
    List<FixtureAssignment> assignments,
  ) async {
    for (final assignment in assignments) {
      final id = await tx.insert('matches', {
        'tournament_id': tournamentId, 'status': 'scheduled',
        // Fixtures have no invented play date; this is an ordering sentinel.
        'played_at': '', 'round_number': assignment.round,
        'fixture_slot': assignment.slot, 'is_bye': assignment.bye ? 1 : 0,
      });
      final sides = [assignment.home, assignment.away];
      for (var side = 0; side < sides.length; side++) {
        for (var position = 0; position < sides[side].length; position++) {
          await tx.insert('match_participants', {
            'match_id': id,
            'tournament_id': tournamentId,
            'player_id': sides[side][position],
            'side': side,
            'position': position,
          });
        }
      }
    }
  }

  Future<void> generateFixtures(int tournamentId) =>
      _run('generate fixtures', () async {
        final db = await database.database;
        await db.transaction((tx) async {
          final tournament = await _editable(tx, tournamentId);
          if (tournament['game'] == 'Chess' ||
              ![
                'League',
                'Round Robin',
                'Knockout',
              ].contains(tournament['format'])) {
            throw StateError(
              'This format uses manual matches or an external chess engine.',
            );
          }
          if ((await _history(tx, tournamentId)).isNotEmpty) {
            throw StateError(
              'Fixtures can only be generated before the first match. Existing matches are preserved.',
            );
          }
          final teams = fixtureTeams(
            (await _players(tx, tournamentId)).map((p) => p.id).toList(),
            tournament['team_size'] as int,
          );
          await _insertFixtures(
            tx,
            tournamentId,
            tournament['format'] == 'Knockout'
                ? knockoutSchedule(teams, 1)
                : leagueSchedule(teams),
          );
        });
      });

  Future<void> advanceKnockout(
    int tournamentId,
  ) => _run('advance round', () async {
    final db = await database.database;
    await db.transaction((tx) async {
      final tournament = await _editable(tx, tournamentId);
      if (tournament['game'] == 'Chess' || tournament['format'] != 'Knockout') {
        throw StateError('Only non-chess knockout brackets can advance.');
      }
      final history = (await _history(
        tx,
        tournamentId,
      )).where((m) => m.fixture).toList();
      if (history.isEmpty) throw StateError('Generate the first round first.');
      final round = history.last.roundNumber!;
      final current = history.where((m) => m.roundNumber == round).toList();
      if (current.any((m) => _winner(m) == null)) {
        throw StateError(
          'Complete every match in the current round before advancing.',
        );
      }
      if (current.length == 1) {
        throw StateError(
          'The final is complete. Finish the tournament to archive it.',
        );
      }
      final winners = [
        for (final match in current)
          _winner(match) == 0 ? match.homePlayerIds : match.awayPlayerIds,
      ];
      await _insertFixtures(
        tx,
        tournamentId,
        knockoutSchedule(winners, round + 1),
      );
    });
  });

  Future<void> deleteMatch(int tournamentId, int matchId) => _run(
    'delete match',
    () async {
      final db = await database.database;
      await db.transaction((tx) async {
        await _editable(tx, tournamentId);
        final target = (await _history(
          tx,
          tournamentId,
        )).where((m) => m.id == matchId).firstOrNull;
        if (target?.fixture == true) {
          throw StateError(
            'Generated fixtures cannot be deleted. Edit their results instead.',
          );
        }
        final count = await tx.delete(
          'matches',
          where: 'id = ? AND tournament_id = ?',
          whereArgs: [matchId, tournamentId],
        );
        if (count != 1) throw StateError('Match no longer exists');
      });
    },
  );
}
