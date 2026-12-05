import 'dart:io';

import 'package:bracketup/data/chess_integration.dart';
import 'package:bracketup/data/standings.dart';
import 'package:bracketup/data/tournament.dart';
import 'package:bracketup/data/tournament_database.dart';
import 'package:bracketup/data/tournament_repository.dart';
import 'package:bracketup/features/chess/application/chess_controller.dart';
import 'package:bracketup/features/chess/data/sqlite_chess_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory folder;
  late TournamentDatabase database;
  late TournamentRepository repo;
  late SqliteChessStore store;

  void open() {
    database = TournamentDatabase(
      factory: databaseFactoryFfi,
      databasePath: '${folder.path}/chess.db',
    );
    repo = TournamentRepository(database);
    store = SqliteChessStore(database);
  }

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('chess-');
    open();
  });
  tearDown(() async {
    await database.close();
    await folder.delete(recursive: true);
  });
  Future<void> reopen() async {
    await database.close();
    open();
  }

  Future<CompetitionPreview> create(
    int count, {
    ChessSettings settings = const ChessSettings(rounds: 3, drawSeed: 5),
    Map<String, int> elo = const {},
  }) async {
    final cup = CompetitionPreview(
      name: 'Club Swiss',
      game: 'Chess',
      format: 'Swiss',
      players: List.generate(count, (i) => 'Player $i'),
      chessSettings: settings,
      initialElo: elo,
    );
    await repo.create(cup);
    return cup;
  }

  Future<ChessController> controller(CompetitionPreview cup) async {
    final c = ChessController(store: store, tournamentId: cup.id!);
    await c.load();
    return c;
  }

  Map<int, ChessOutcome?> allWhiteWins(ChessRoundData round) => {
    for (final board in round.games) board.board: ChessOutcome.whiteWin,
  };

  test('settings and Elo are saved with the tournament and reload', () async {
    final cup = await create(
      5,
      settings: const ChessSettings(
        rounds: 4,
        pairingMode: ChessPairingMode.elo,
        tieBreaks: [ChessTieBreak.sonnebornBerger],
        drawSeed: 99,
      ),
      elo: {'Player 0': 1500, 'Player 3': 2100},
    );
    await reopen();
    final state = await store.load(cup.id!);
    expect(state.settings.rounds, 4);
    expect(state.settings.pairingMode, ChessPairingMode.elo);
    expect(state.settings.tieBreaks, [ChessTieBreak.sonnebornBerger]);
    expect(state.settings.drawSeed, 99);
    expect(state.players.map((p) => p.elo), [1500, null, null, 2100, null]);
    expect(state.revision, 0);
    final loaded = (await repo.read(cup.id!))!;
    expect(loaded.playerRecords[3].elo, 2100);
  });

  test('invalid settings and Elo are rejected on creation', () async {
    await expectLater(
      create(4, settings: const ChessSettings(rounds: 4)),
      throwsA(isA<TournamentStorageException>()),
    );
    await expectLater(
      create(4, elo: {'Player 1': 50}),
      throwsA(isA<TournamentStorageException>()),
    );
    expect(await repo.readAll(), isEmpty, reason: 'nothing half-saved');
  });

  test('rounds, boards, colours, byes and results survive a restart', () async {
    final cup = await create(5);
    final chess = await controller(cup);
    expect(await chess.generateNextRound(), isNull);
    final round = chess.currentRound!;
    expect(round.games, hasLength(2));
    expect(round.bye, isNotNull);
    expect(await chess.saveResults(1, allWhiteWins(round)), isNull);
    chess.dispose();

    await reopen();
    final reloaded = await controller(cup);
    final saved = reloaded.currentRound!;
    expect(saved.number, 1);
    expect(
      saved.boards.map((b) => (b.board, b.whitePlayerId, b.blackPlayerId)),
      round.boards.map((b) => (b.board, b.whitePlayerId, b.blackPlayerId)),
    );
    expect(saved.bye!.outcome, ChessOutcome.bye);
    expect(
      saved.games.every((b) => b.outcome == ChessOutcome.whiteWin),
      isTrue,
    );
    final bye = reloaded.standingOf(saved.bye!.whitePlayerId)!;
    expect(bye.points, 1);
    expect(bye.wins, 0);
    final white = reloaded.standingOf(saved.games.first.whitePlayerId)!;
    expect(white.points, 1);
    // Reopening never re-pairs: round 2 is only created on request.
    expect(reloaded.generatedRounds, 1);
    expect(await reloaded.generateNextRound(), isNull);
    expect(reloaded.generatedRounds, 2);
    expect(
      reloaded.state!.rounds[1].bye!.whitePlayerId,
      isNot(saved.bye!.whitePlayerId),
    );
    reloaded.dispose();
  });

  test('a new round needs every previous result; limit is enforced', () async {
    final cup = await create(4, settings: const ChessSettings(rounds: 2));
    final chess = await controller(cup);
    expect(await chess.generateNextRound(), isNull);
    final blocked = await chess.generateNextRound();
    expect(blocked, contains('Round 1'));
    expect(chess.generatedRounds, 1);
    // Partial results are kept, still blocking the next round.
    final first = chess.currentRound!.games.first.board;
    expect(await chess.saveResults(1, {first: ChessOutcome.draw}), isNull);
    expect(chess.currentRound!.pendingGames, 1);
    expect(await chess.generateNextRound(), isNotNull);
    expect(
      await chess.saveResults(1, allWhiteWins(chess.currentRound!)),
      isNull,
    );
    expect(await chess.generateNextRound(), isNull);
    expect(
      await chess.saveResults(2, allWhiteWins(chess.currentRound!)),
      isNull,
    );
    final limit = await chess.generateNextRound();
    expect(limit, contains('All 2 rounds'));
    expect(chess.generatedRounds, 2);
    expect(chess.generateBlocker, contains('All 2 rounds'));
    chess.dispose();
  });

  test('stale revisions and duplicate rounds are rejected', () async {
    final cup = await create(4);
    final state = await store.load(cup.id!);
    const round = ChessRoundData(
      number: 1,
      boards: [
        ChessBoardData(board: 1, whitePlayerId: 1, blackPlayerId: 2),
        ChessBoardData(board: 2, whitePlayerId: 3, blackPlayerId: 4),
      ],
    );
    final ids = state.playerIds;
    final real = ChessRoundData(
      number: 1,
      boards: [
        ChessBoardData(board: 1, whitePlayerId: ids[0], blackPlayerId: ids[1]),
        ChessBoardData(board: 2, whitePlayerId: ids[2], blackPlayerId: ids[3]),
      ],
    );
    await store.saveRound(cup.id!, real, expectedRevision: state.revision);
    // A double tap repeats the same request with the old revision.
    await expectLater(
      store.saveRound(cup.id!, real, expectedRevision: state.revision),
      throwsA(
        isA<ChessStoreException>().having((e) => e.conflict, 'conflict', true),
      ),
    );
    final after = await store.load(cup.id!);
    expect(after.rounds, hasLength(1));
    expect(after.revision, state.revision + 1);
    await expectLater(
      store.saveResults(cup.id!, 1, {
        1: ChessOutcome.draw,
      }, expectedRevision: state.revision),
      throwsA(isA<ChessStoreException>()),
    );
    // Foreign players, rematches and duplicates in a round are refused.
    await expectLater(
      store.saveRound(
        cup.id!,
        const ChessRoundData(number: 2, boards: []),
        expectedRevision: after.revision,
      ),
      throwsA(isA<ChessStoreException>()),
    );
    expect(round.boards, hasLength(2));
    await store.saveResults(cup.id!, 1, {
      1: ChessOutcome.whiteWin,
      2: ChessOutcome.blackWin,
    }, expectedRevision: after.revision);
    final rematch = ChessRoundData(
      number: 2,
      boards: [
        ChessBoardData(board: 1, whitePlayerId: ids[1], blackPlayerId: ids[0]),
        ChessBoardData(board: 2, whitePlayerId: ids[3], blackPlayerId: ids[2]),
      ],
    );
    await expectLater(
      store.saveRound(cup.id!, rematch, expectedRevision: after.revision + 1),
      throwsA(
        isA<ChessStoreException>().having(
          (e) => e.message,
          'message',
          contains('repeats a pairing'),
        ),
      ),
    );
    final twice = ChessRoundData(
      number: 2,
      boards: [
        ChessBoardData(board: 1, whitePlayerId: ids[0], blackPlayerId: ids[2]),
        ChessBoardData(board: 2, whitePlayerId: ids[0], blackPlayerId: ids[3]),
      ],
    );
    await expectLater(
      store.saveRound(cup.id!, twice, expectedRevision: after.revision + 1),
      throwsA(isA<ChessStoreException>()),
    );
    expect((await store.load(cup.id!)).rounds, hasLength(1));
  });

  test('a failing write rolls back the whole round', () async {
    final cup = await create(6);
    final chess = await controller(cup);
    final db = await database.database;
    await db.execute(
      "CREATE TRIGGER fail_board BEFORE INSERT ON chess_boards WHEN NEW.board = 2 BEGIN SELECT RAISE(ABORT, 'simulated failure'); END",
    );
    final error = await chess.generateNextRound();
    expect(error, isNotNull);
    expect(await db.query('chess_rounds'), isEmpty);
    expect(await db.query('chess_boards'), isEmpty);
    expect((await store.load(cup.id!)).revision, 0);
    await db.execute('DROP TRIGGER fail_board');
    expect(await chess.generateNextRound(), isNull);
    expect(chess.currentRound!.games, hasLength(3));
    chess.dispose();
  });

  test('roster, Elo and starting order lock after round 1', () async {
    final cup = await create(4);
    final chess = await controller(cup);
    final player = cup.playerRecords.first.id;
    expect(await chess.setElo(player, 1800), isNull);
    expect(chess.player(player)!.elo, 1800);
    expect(await chess.setElo(player, 5000), contains('Elo'));
    final added = await repo.addChessPlayer(cup.id!, 'Late', 1600);
    expect(added.elo, 1600);
    await chess.load();
    expect(chess.state!.players, hasLength(5));
    expect(await chess.generateNextRound(), isNull);
    expect(await chess.setElo(player, 1900), contains('locked'));
    await expectLater(
      repo.addChessPlayer(cup.id!, 'Too late', null),
      throwsA(isA<TournamentStorageException>()),
    );
    final settings = chess.state!.settings;
    expect(
      await chess.saveSettings(
        settings.copyWith(pairingMode: ChessPairingMode.elo),
      ),
      contains('locked'),
    );
    expect(await chess.saveSettings(settings.copyWith(rounds: 0)), isNotNull);
    expect(await chess.saveSettings(settings.copyWith(rounds: 9)), isNotNull);
    expect(
      await chess.saveSettings(
        settings.copyWith(
          rounds: 4,
          tieBreaks: [ChessTieBreak.sonnebornBerger],
        ),
      ),
      isNull,
    );
    await reopen();
    final state = await store.load(cup.id!);
    expect(state.settings.rounds, 4);
    expect(state.settings.tieBreaks, [ChessTieBreak.sonnebornBerger]);
    chess.dispose();
  });

  test(
    'finishing needs complete results; archived data is read-only',
    () async {
      final cup = await create(4, settings: const ChessSettings(rounds: 1));
      final chess = await controller(cup);
      expect(await chess.generateNextRound(), isNull);
      cup.finished = true;
      await expectLater(
        repo.update(cup),
        throwsA(isA<TournamentStorageException>()),
      );
      cup.finished = false;
      expect(
        await chess.saveResults(1, allWhiteWins(chess.currentRound!)),
        isNull,
      );
      expect(chess.allRoundsPlayed, isTrue);
      cup.finished = true;
      await repo.update(cup);
      await chess.load();
      expect(chess.finished, isTrue);
      expect(chess.standings.first.points, 1);
      expect(
        await chess.saveResults(1, {1: ChessOutcome.draw}),
        contains('read-only'),
      );
      expect(await chess.generateNextRound(), isNotNull);
      await reopen();
      final archived = (await repo.readAll()).single;
      expect(archived.finished, isTrue);
      expect(archived.chess, isTrue);
      expect(calculateStandings(archived), isEmpty);
      expect((await store.load(cup.id!)).rounds.single.complete, isTrue);
      chess.dispose();
    },
  );

  test('changing a saved result updates the standings', () async {
    final cup = await create(4);
    final chess = await controller(cup);
    await chess.generateNextRound();
    final board = chess.currentRound!.games.first;
    await chess.saveResults(1, allWhiteWins(chess.currentRound!));
    expect(chess.standingOf(board.whitePlayerId)!.points, 1);
    await chess.generateNextRound();
    // Results of an earlier round can be corrected, not cleared.
    expect(
      await chess.saveResults(1, {board.board: ChessOutcome.blackWin}),
      isNull,
    );
    expect(chess.standingOf(board.whitePlayerId)!.points, 0);
    expect(chess.standingOf(board.blackPlayerId!)!.points, 1);
    expect(
      await chess.saveResults(1, {board.board: null}),
      contains('cannot be cleared'),
    );
    chess.dispose();
  });

  test('deleting a chess tournament removes its chess rows', () async {
    final cup = await create(5);
    final chess = await controller(cup);
    await chess.generateNextRound();
    await repo.delete(cup.id!);
    final db = await database.database;
    for (final table in [
      'chess_settings',
      'chess_rounds',
      'chess_boards',
      'chess_byes',
    ]) {
      expect(await db.query(table), isEmpty, reason: table);
    }
    chess.dispose();
  });

  test(
    'active and archived deletion remove chess rounds, byes and results',
    () async {
      final db = await database.database;
      Future<void> expectNoChessRows(int id) async {
        for (final table in [
          'players',
          'chess_settings',
          'chess_rounds',
          'chess_boards',
          'chess_byes',
        ]) {
          expect(
            await db.query(table, where: 'tournament_id = ?', whereArgs: [id]),
            isEmpty,
            reason: table,
          );
        }
      }

      final active = await create(5);
      final activeChess = await controller(active);
      expect(await activeChess.generateNextRound(), isNull);
      expect(activeChess.currentRound!.bye, isNotNull);
      expect(
        await activeChess.saveResults(
          1,
          allWhiteWins(activeChess.currentRound!),
        ),
        isNull,
      );
      expect(await activeChess.generateNextRound(), isNull);

      final archived = await create(
        5,
        settings: const ChessSettings(rounds: 1, drawSeed: 5),
      );
      final archivedChess = await controller(archived);
      expect(await archivedChess.generateNextRound(), isNull);
      expect(
        await archivedChess.saveResults(
          1,
          allWhiteWins(archivedChess.currentRound!),
        ),
        isNull,
      );
      archived.finished = true;
      await repo.update(archived);

      // Each path only deletes tournaments in its own state.
      await expectLater(
        repo.deleteArchived(active.id!),
        throwsA(isA<TournamentStorageException>()),
      );
      await expectLater(
        repo.delete(archived.id!, activeOnly: true),
        throwsA(isA<TournamentStorageException>()),
      );

      await repo.delete(active.id!, activeOnly: true);
      await expectNoChessRows(active.id!);
      expect((await store.load(archived.id!)).rounds, hasLength(1));

      await repo.deleteArchived(archived.id!);
      await expectNoChessRows(archived.id!);
      expect(await repo.readAll(), isEmpty);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      activeChess.dispose();
      archivedChess.dispose();
    },
  );

  test('v3 to v4 migration keeps existing data and enables chess', () async {
    await database.close();
    final old = await databaseFactoryFfi.openDatabase(
      '${folder.path}/chess.db',
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, version) async {
          final schema = await File('test/fixtures/schema_v2.sql')
              .readAsString();
          for (final statement in schema.split(';')) {
            if (statement.trim().isNotEmpty) await db.execute(statement);
          }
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
        },
      ),
    );
    final football = CompetitionPreview(
      name: 'League',
      game: 'Football',
      format: 'Season Tracker',
      players: ['Ada', 'Ece'],
    );
    await old.insert('tournaments', {'id': 7, ...football.toMap()});
    final legacyChess = CompetitionPreview(
      name: 'Old Chess',
      game: 'Chess',
      format: 'Swiss',
      players: ['A', 'B', 'C'],
    );
    await old.insert('tournaments', {'id': 8, ...legacyChess.toMap()});
    // A chess tournament without players must still migrate.
    await old.insert('tournaments', {
      'id': 9,
      ...CompetitionPreview(
        name: 'Empty Chess',
        game: 'Chess',
        format: 'Swiss',
      ).toMap(),
    });
    var id = 100;
    for (final (tournament, name) in [
      (7, 'Ada'),
      (7, 'Ece'),
      (8, 'A'),
      (8, 'B'),
      (8, 'C'),
    ]) {
      await old.insert('players', {
        'id': id++,
        'tournament_id': tournament,
        'name': name,
        'name_key': name.toLowerCase(),
      });
    }
    await old.insert('matches', {
      'id': 50,
      'tournament_id': 7,
      'status': 'completed',
      'played_at': '2026-11-03T10:00:00Z',
    });
    for (var side = 0; side < 2; side++) {
      await old.insert('match_participants', {
        'match_id': 50,
        'tournament_id': 7,
        'player_id': 100 + side,
        'side': side,
        'position': 0,
      });
    }
    await old.insert('match_results', {
      'match_id': 50,
      'tournament_id': 7,
      'home_score': 2,
      'away_score': 1,
    });
    await old.close();

    open();
    final db = await database.database;
    expect(await db.getVersion(), 4);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    final league = (await repo.read(7))!;
    expect(league.players, ['Ada', 'Ece']);
    expect(league.matches.single.homeScore, 2);
    expect(calculateStandings(league).first.points, 3);
    final chessState = await store.load(8);
    expect(chessState.players.map((p) => p.name), ['A', 'B', 'C']);
    expect(chessState.players.every((p) => p.elo == null), isTrue);
    expect(chessState.settings.rounds, ChessSettings.suggestedRounds(3));
    expect(chessState.rounds, isEmpty);
    final empty = await store.load(9);
    expect(empty.players, isEmpty);
    expect(empty.settings.rounds, 1);
    final chess = ChessController(store: store, tournamentId: 8);
    await chess.load();
    expect(await chess.generateNextRound(), isNull);
    expect(chess.currentRound!.bye, isNotNull);
    chess.dispose();
  });
}
