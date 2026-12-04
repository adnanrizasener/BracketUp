import 'dart:io';

import 'package:bracketup/data/standings.dart';
import 'package:bracketup/data/tournament.dart';
import 'package:bracketup/data/tournament_database.dart';
import 'package:bracketup/data/tournament_repository.dart';
import 'package:bracketup/features/competition/presentation/preview_session.dart'
    show PreviewSession;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Exact v1 table, intentionally independent of the current schema implementation.
const v1Schema = '''CREATE TABLE tournaments (
  id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, game TEXT NOT NULL,
  format TEXT NOT NULL, team_size INTEGER NOT NULL, players TEXT NOT NULL,
  finished INTEGER NOT NULL DEFAULT 0 CHECK (finished IN (0, 1)),
  winner_only INTEGER NOT NULL CHECK (winner_only IN (0, 1)),
  show_stats INTEGER NOT NULL CHECK (show_stats IN (0, 1)),
  win_points TEXT NOT NULL, draw_points TEXT NOT NULL, loss_points TEXT NOT NULL
)''';

void main() {
  sqfliteFfiInit();
  late Directory folder;
  late TournamentDatabase database;
  late TournamentRepository repository;
  late String location;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('bracketup-phase2-');
    location = '${folder.path}/bracketup.db';
    database = TournamentDatabase(
      factory: databaseFactoryFfi,
      databasePath: location,
    );
    repository = TournamentRepository(database);
  });
  tearDown(() async {
    await database.close();
    await folder.delete(recursive: true);
  });

  Future<void> reopen() async {
    await database.close();
    database = TournamentDatabase(
      factory: databaseFactoryFfi,
      databasePath: location,
    );
    repository = TournamentRepository(database);
  }

  Future<CompetitionPreview> create({
    String game = 'Football',
    String format = 'League',
    int teamSize = 1,
    bool winnerOnly = false,
    String win = '3',
    String draw = '1',
    String loss = '0',
  }) async {
    final tournament = CompetitionPreview(
      name: 'Cup',
      game: game,
      format: format,
      teamSize: teamSize,
      winnerOnly: winnerOnly,
      winPoints: win,
      drawPoints: draw,
      lossPoints: loss,
      players: [
        'Ada',
        'Ece',
        if (teamSize == 2) ...['Ali', 'Can'],
      ],
    );
    await repository.create(tournament);
    return tournament;
  }

  MatchPreview result(
    CompetitionPreview tournament, {
    int? id,
    int? home = 2,
    int? away = 1,
    int? winner,
    String status = 'completed',
    String date = '2026-10-30T12:00:00.000Z',
  }) {
    final size = tournament.teamSize;
    final homeIds = tournament.playerRecords
        .take(size)
        .map((p) => p.id)
        .toList();
    final awayIds = tournament.playerRecords
        .skip(size)
        .take(size)
        .map((p) => p.id)
        .toList();
    return MatchPreview(
      id: id,
      home: 'ignored display label',
      away: 'ignored display label',
      homePlayerIds: homeIds,
      awayPlayerIds: awayIds,
      homeScore: home,
      awayScore: away,
      winnerSide: winner,
      status: status,
      date: date,
      homeClub: 'Home club',
      awayClub: 'Away club',
    );
  }

  test('v1 migration preserves tournaments, settings, names and IDs without duplicating players', () async {
    final old = await databaseFactoryFfi.openDatabase(
      location,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) => db.execute(v1Schema),
      ),
    );
    final original = CompetitionPreview(
      name: 'Existing cup',
      game: 'Custom Game',
      format: 'League',
      teamSize: 2,
      winnerOnly: true,
      showStats: false,
      winPoints: '7',
      drawPoints: '2',
      lossPoints: '1',
      finished: true,
      players: ['Ada', 'Ece', '\u0130hsan', 'A + B'],
    );
    await old.insert('tournaments', {'id': 27, ...original.toMap()});
    await old.close();
    final migrated = (await repository.read(27))!;
    expect(migrated.id, 27);
    expect(migrated.toMap(), original.toMap());
    expect(migrated.playerRecords, hasLength(4));
    expect(migrated.matches, isEmpty);
    final ids = migrated.playerRecords.map((p) => p.id).toList();
    await reopen();
    for (var i = 0; i < 3; i++) {
      final loaded = (await repository.readAll()).single;
      expect(loaded.playerRecords.map((p) => p.id), ids);
    }
    expect((await (await database.database).query('players')), hasLength(4));
    expect(
      await (await database.database).getVersion(),
      TournamentDatabase.schemaVersion,
    );
  });

  test('player add, rename and remove persist across reopen', () async {
    final tournament = await create();
    final adaId = tournament.playerRecords.first.id;
    final added = await repository.addPlayer(tournament.id!, 'Veli');
    await repository.renamePlayer(tournament.id!, adaId, 'Ada Lovelace');
    await repository.removePlayer(tournament.id!, added.id);
    await reopen();
    final loaded = (await repository.read(tournament.id!))!;
    expect(loaded.players, ['Ada Lovelace', 'Ece']);
    expect(loaded.playerRecords.first.id, adaId);
    await expectLater(
      repository.addPlayer(tournament.id!, ' ADA LOVELACE '),
      throwsA(isA<TournamentStorageException>()),
    );
    expect(
      (await repository.read(tournament.id!))!.playerRecords,
      hasLength(2),
    );
  });

  test(
    'scores, participants, clubs, status and ordered history survive reopening',
    () async {
      final tournament = await create(teamSize: 2);
      final first = await repository.saveMatch(
        tournament.id!,
        result(tournament, date: '2026-10-29T12:00:00.000Z'),
      );
      final second = await repository.saveMatch(
        tournament.id!,
        result(tournament, home: 4, away: 4),
      );
      final scheduled = await repository.saveMatch(
        tournament.id!,
        result(
          tournament,
          home: null,
          away: null,
          status: 'scheduled',
          date: '2026-10-31T12:00:00.000Z',
        ),
      );
      await reopen();
      final loaded = (await repository.read(tournament.id!))!;
      expect(loaded.matches.map((m) => m.id), [
        scheduled.id,
        second.id,
        first.id,
      ]);
      final saved = loaded.matches.last;
      expect(saved.home, 'Ada + Ece');
      expect(saved.away, 'Ali + Can');
      expect(
        saved.homePlayerIds,
        tournament.playerRecords.take(2).map((p) => p.id),
      );
      expect(saved.homeScore, 2);
      expect(saved.awayScore, 1);
      expect(saved.homeClub, 'Home club');
      expect(saved.awayClub, 'Away club');
      expect(saved.date, '2026-10-29T12:00:00.000Z');
      expect(saved.status, 'completed');
      expect(loaded.matches.first.result, 'Scheduled');
      expect(
        (await repository.loadHistory(tournament.id!)).map((m) => m.id),
        loaded.matches.map((m) => m.id),
      );
      final rows = calculateStandings(loaded);
      expect(rows.first.played, 2);
      expect(rows.first.wins, 1);
      expect(rows.first.draws, 1);
      expect(rows.first.scored, 6);
      expect(rows.first.conceded, 5);
      expect(rows.first.points, 4);
    },
  );

  test(
    'custom win draw loss points derive standings from stored results',
    () async {
      final tournament = await create(win: '5', draw: '2', loss: '1');
      await repository.saveMatch(
        tournament.id!,
        result(tournament, home: 3, away: 1),
      );
      await repository.saveMatch(
        tournament.id!,
        result(tournament, home: 2, away: 2),
      );
      await repository.saveMatch(
        tournament.id!,
        result(tournament, home: 0, away: 1),
      );
      await reopen();
      final rows = calculateStandings((await repository.read(tournament.id!))!);
      expect(rows.map((r) => r.player.name), ['Ada', 'Ece']);
      for (final row in rows) {
        expect(row.played, 3);
        expect(row.wins, 1);
        expect(row.draws, 1);
        expect(row.losses, 1);
        expect(row.points, 8);
      }
      expect(rows.first.scored, 5);
      expect(rows.first.conceded, 4);
      expect(rows.first.difference, 1);
    },
  );

  test('editing and deleting a result recalculate standings without duplicate history', () async {
    final tournament = await create();
    final session = PreviewSession(repository: repository);
    addTearDown(session.dispose);
    await session.load();
    final current = session.competitions.single;
    await session.saveMatch(current, result(tournament));
    final original = current.matches.single;
    expect(calculateStandings(current).first.player.name, 'Ada');
    await session.saveMatch(
      current,
      result(tournament, id: original.id, home: 0, away: 3),
      previous: original,
    );
    expect(current.matches, hasLength(1));
    expect(calculateStandings(current).first.player.name, 'Ece');
    await reopen();
    final loaded = (await repository.read(tournament.id!))!;
    expect(loaded.matches.single.id, original.id);
    expect(loaded.matches.single.awayScore, 3);
    expect(calculateStandings(loaded).first.player.name, 'Ece');
    await session.deleteMatch(current, current.matches.single);
    expect(calculateStandings(current).every((r) => r.played == 0), isTrue);
    expect(await repository.loadHistory(tournament.id!), isEmpty);
  });

  test(
    'winner-only results persist and use configured win and loss points',
    () async {
      final tournament = await create(
        game: 'Custom Game',
        winnerOnly: true,
        win: '5',
        loss: '1',
      );
      await repository.saveMatch(
        tournament.id!,
        result(tournament, home: null, away: null, winner: 1),
      );
      await reopen();
      final loaded = (await repository.read(tournament.id!))!;
      expect(loaded.matches.single.result, 'Winner: Ece');
      final rows = calculateStandings(loaded);
      expect(rows.first.player.name, 'Ece');
      expect(rows.first.points, 5);
      expect(rows.last.losses, 1);
      expect(rows.last.points, 1);
      expect(rows.every((r) => r.scored == 0 && r.conceded == 0), isTrue);
    },
  );

  test('tournaments stay independent and foreign keys reject cross-tournament players', () async {
    final first = await create();
    final second = await create();
    final saved = await repository.saveMatch(first.id!, result(first));
    await repository.addPlayer(second.id!, 'Veli');
    await expectLater(
      repository.saveMatch(second.id!, result(first)),
      throwsA(isA<TournamentStorageException>()),
    );
    final db = await database.database;
    expect((await db.rawQuery('PRAGMA foreign_keys')).single.values.single, 1);
    await expectLater(
      db.insert('match_participants', {
        'match_id': saved.id,
        'tournament_id': first.id,
        'player_id': second.playerRecords.first.id,
        'side': 0,
        'position': 10,
      }),
      throwsA(isA<DatabaseException>()),
    );
    await reopen();
    expect((await repository.read(first.id!))!.matches, hasLength(1));
    expect((await repository.read(second.id!))!.matches, isEmpty);
    expect((await repository.read(first.id!))!.players, ['Ada', 'Ece']);
    expect((await repository.read(second.id!))!.players, [
      'Ada',
      'Ece',
      'Veli',
    ]);
    await expectLater(
      repository.deleteMatch(second.id!, saved.id!),
      throwsA(isA<TournamentStorageException>()),
    );
    expect(await repository.loadHistory(first.id!), hasLength(1));
  });

  test('invalid scores and missing players fail atomically; referenced players are protected', () async {
    final tournament = await create(game: 'Basketball');
    for (final invalid in [
      result(tournament, home: -1),
      result(tournament, home: 1, away: 1),
      result(tournament, home: null),
      result(tournament, winner: 0),
    ]) {
      await expectLater(
        repository.saveMatch(tournament.id!, invalid),
        throwsA(isA<TournamentStorageException>()),
      );
    }
    final removed = tournament.playerRecords.last;
    await repository.removePlayer(tournament.id!, removed.id);
    await expectLater(
      repository.saveMatch(tournament.id!, result(tournament)),
      throwsA(isA<TournamentStorageException>()),
    );
    expect(await repository.loadHistory(tournament.id!), isEmpty);
    final added = await repository.addPlayer(tournament.id!, 'New player');
    tournament.replacePlayers([...tournament.playerRecords.take(1), added]);
    final saved = await repository.saveMatch(
      tournament.id!,
      result(tournament),
    );
    await expectLater(
      repository.removePlayer(tournament.id!, added.id),
      throwsA(isA<TournamentStorageException>()),
    );
    // Failed edits preserve the original result and participants.
    await expectLater(
      repository.saveMatch(
        tournament.id!,
        result(tournament, id: saved.id, home: -2),
      ),
      throwsA(isA<TournamentStorageException>()),
    );
    expect((await repository.loadHistory(tournament.id!)).single.homeScore, 2);
    await repository.delete(tournament.id!);
    final db = await database.database;
    for (final table in [
      'players',
      'matches',
      'match_participants',
      'match_results',
    ]) {
      expect(await db.query(table), isEmpty);
    }
  });

  test(
    'failed multi-record creation rolls back tournament and player inserts',
    () async {
      final invalid = CompetitionPreview(
        name: 'Invalid',
        game: 'Football',
        format: 'League',
        players: ['Ada', 'ada'],
      );
      await expectLater(
        repository.create(invalid),
        throwsA(isA<TournamentStorageException>()),
      );
      expect(invalid.id, isNull);
      expect(await repository.readAll(), isEmpty);
      expect(await (await database.database).query('players'), isEmpty);
    },
  );

  test('completed tournaments remain read-only after reload', () async {
    final tournament = await create();
    await repository.saveMatch(tournament.id!, result(tournament));
    tournament.finished = true;
    await repository.update(tournament);
    await reopen();
    final loaded = (await repository.read(tournament.id!))!;
    expect(loaded.finished, isTrue);
    await expectLater(
      repository.addPlayer(loaded.id!, 'Other'),
      throwsA(isA<TournamentStorageException>()),
    );
    await expectLater(
      repository.saveMatch(loaded.id!, result(loaded)),
      throwsA(isA<TournamentStorageException>()),
    );
    expect(loaded.matches, hasLength(1));
  });
  test(
    'migration failure rolls back schema changes and leaves v1 data intact',
    () async {
      final old = await databaseFactoryFfi.openDatabase(
        location,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, version) => db.execute(v1Schema),
        ),
      );
      final original = CompetitionPreview(
        name: 'Keep this tournament',
        game: 'Football',
        format: 'League',
      );
      await old.insert('tournaments', {
        'id': 81,
        ...original.toMap(),
        'players': 'invalid JSON',
      });
      await old.close();
      await expectLater(
        repository.readAll(),
        throwsA(isA<TournamentStorageException>()),
      );
      final inspected = await databaseFactoryFfi.openDatabase(location);
      try {
        expect(await inspected.getVersion(), 1);
        expect(
          (await inspected.query('tournaments')).single['name'],
          'Keep this tournament',
        );
        expect(
          await inspected.rawQuery(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'players'",
          ),
          isEmpty,
        );
      } finally {
        await inspected.close();
      }
    },
  );
  test(
    'renaming a participant keeps stable links and refreshes history labels',
    () async {
      final tournament = await create();
      final saved = await repository.saveMatch(
        tournament.id!,
        result(tournament),
      );
      final playerId = tournament.playerRecords.first.id;
      await repository.renamePlayer(tournament.id!, playerId, 'Ada + friends');
      await reopen();
      final loaded = (await repository.read(tournament.id!))!;
      expect(loaded.matches.single.id, saved.id);
      expect(loaded.matches.single.homePlayerIds, [playerId]);
      expect(loaded.matches.single.home, 'Ada + friends');
      expect(calculateStandings(loaded).first.player.name, 'Ada + friends');
    },
  );
}
