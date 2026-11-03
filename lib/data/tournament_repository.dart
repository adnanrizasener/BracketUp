import 'package:sqflite/sqflite.dart';

import 'tournament.dart';
import 'tournament_database.dart';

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
            await _insertPlayer(tx, id, name);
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
            throw ArgumentError('Enter a competition name of 1?60 characters.');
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
              history.any((m) => m.status != 'completed')) {
            throw StateError(
              'Complete or delete scheduled matches before finishing.',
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

  Future<void> delete(int id) => _run('delete', () async {
    final db = await database.database;
    await db.transaction((tx) async {
      await tx.delete('matches', where: 'tournament_id = ?', whereArgs: [id]);
      await tx.delete('tournaments', where: 'id = ?', whereArgs: [id]);
    });
  });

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
    String name,
  ) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 40) {
      throw ArgumentError('Invalid player name');
    }
    if ((await _players(tx, tournamentId)).length >= 32) {
      throw StateError('Maximum 32 players');
    }
    return tx.insert('players', {
      'tournament_id': tournamentId,
      'name': trimmed,
      'name_key': trimmed.toLowerCase(),
    });
  }

  Future<TournamentPlayer> addPlayer(int tournamentId, String name) =>
      _run('add player', () async {
        final db = await database.database;
        return db.transaction((tx) async {
          await _editable(tx, tournamentId);
          final id = await _insertPlayer(tx, tournamentId, name);
          return TournamentPlayer(
            id: id,
            tournamentId: tournamentId,
            name: name.trim(),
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
      WHERE m.tournament_id = ? ORDER BY m.played_at DESC, m.id DESC''',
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
        status: row['status'] as String,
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

  Future<void> deleteMatch(int tournamentId, int matchId) =>
      _run('delete match', () async {
        final db = await database.database;
        await db.transaction((tx) async {
          await _editable(tx, tournamentId);
          final count = await tx.delete(
            'matches',
            where: 'id = ? AND tournament_id = ?',
            whereArgs: [matchId, tournamentId],
          );
          if (count != 1) throw StateError('Match no longer exists');
        });
      });
}
