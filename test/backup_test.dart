import 'dart:convert';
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

class _Device {
  _Device(String path)
    : database = TournamentDatabase(
        factory: databaseFactoryFfi,
        databasePath: path,
      ) {
    repo = TournamentRepository(database);
    store = SqliteChessStore(database);
  }
  final TournamentDatabase database;
  late final TournamentRepository repo;
  late final SqliteChessStore store;

  /// Everything a user can see, by name instead of device-specific ids.
  Future<List<Object?>> snapshot() async => [
    for (final cup in await repo.readAll())
      [
        cup.toMap(),
        [for (final p in cup.playerRecords) '${p.name}/${p.elo}'],
        [
          for (final m in cup.matches)
            [
              m.status,
              m.date,
              m.home,
              m.away,
              m.homeScore,
              m.awayScore,
              m.winnerSide,
              m.roundNumber,
              m.fixtureSlot,
              m.homeClub,
              m.awayClub,
            ],
        ],
        [
          for (final s in calculateStandings(cup))
            '${s.player.name} ${s.played} ${s.points} ${s.difference}',
        ],
        if (cup.chess) await _chess(cup.id!),
      ],
  ];

  Future<List<Object?>> _chess(int id) async {
    final state = await store.load(id);
    final names = {for (final p in state.players) p.id: p.name};
    return [
      state.settings.rounds,
      state.settings.pairingMode,
      state.settings.tieBreaks,
      state.settings.drawSeed,
      state.revision,
      state.finished,
      for (final round in state.rounds)
        [
          for (final b in round.boards)
            '${b.board} ${names[b.whitePlayerId]} ${names[b.blackPlayerId]} ${b.outcome}',
        ],
    ];
  }
}

void main() {
  sqfliteFfiInit();
  late Directory folder;
  late _Device source;
  late _Device target;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('bracketup-backup-');
    source = _Device('${folder.path}/source.db');
    target = _Device('${folder.path}/target.db');
  });
  tearDown(() async {
    await source.database.close();
    await target.database.close();
    await folder.delete(recursive: true);
  });

  Future<CompetitionPreview> league(
    TournamentRepository repo,
    String name, {
    bool finish = false,
  }) async {
    final cup = CompetitionPreview(
      name: name,
      game: 'Football',
      format: 'Round Robin',
      players: ['Ada', 'Ece', 'Ali', 'Can'],
    );
    await repo.create(cup);
    await repo.generateFixtures(cup.id!);
    final fixtures = await repo.loadHistory(cup.id!);
    // Complete all but one fixture unless the cup is finished.
    for (final match in fixtures.skip(finish ? 0 : 1)) {
      await repo.saveMatch(
        cup.id!,
        MatchPreview(
          id: match.id,
          home: match.home,
          away: match.away,
          homePlayerIds: match.homePlayerIds,
          awayPlayerIds: match.awayPlayerIds,
          homeScore: match.homePlayerIds.first,
          awayScore: 1,
          date: '2026-10-30T12:00:00Z',
          homeClub: 'Club ${match.homePlayerIds.first}',
        ),
      );
    }
    if (finish) {
      cup.finished = true;
      await repo.update(cup);
    }
    return cup;
  }

  Future<void> fillSource() async {
    await league(source.repo, 'Friday Cup');
    await league(source.repo, 'Old Cup', finish: true);
    final free = CompetitionPreview(
      name: 'Billiards',
      game: 'Custom Game',
      format: 'Free Play',
      winnerOnly: true,
      players: ['Ada', 'Ece'],
    );
    await source.repo.create(free);
    await source.repo.saveMatch(
      free.id!,
      MatchPreview(
        home: 'Ada',
        away: 'Ece',
        homePlayerIds: free.playerIds(['Ada']),
        awayPlayerIds: free.playerIds(['Ece']),
        winnerSide: 1,
        date: '2026-11-01T18:00:00Z',
      ),
    );
    final chess = CompetitionPreview(
      name: 'Club Swiss',
      game: 'Chess',
      format: 'Swiss',
      players: ['P1', 'P2', 'P3', 'P4', 'P5'],
      chessSettings: const ChessSettings(
        rounds: 4,
        pairingMode: ChessPairingMode.elo,
        drawSeed: 11,
      ),
      initialElo: {'P1': 1500, 'P4': 2100},
    );
    await source.repo.create(chess);
    final controller = ChessController(
      store: source.store,
      tournamentId: chess.id!,
    );
    await controller.load();
    for (var round = 1; round <= 2; round++) {
      expect(await controller.generateNextRound(), isNull);
      expect(
        await controller.saveResults(round, {
          for (final board in controller.currentRound!.games)
            board.board: board.board.isOdd
                ? ChessOutcome.draw
                : ChessOutcome.whiteWin,
        }),
        isNull,
      );
    }
    controller.dispose();
  }

  Future<TournamentBackup> backupOf(_Device device) async =>
      TournamentBackup.parse(jsonEncode(await device.repo.exportBackup()));

  test('export then import restores every competition exactly', () async {
    await fillSource();
    final json = jsonEncode(await source.repo.exportBackup());
    final decoded = jsonDecode(json) as Map<String, Object?>;
    expect(decoded['format'], 'bracketup-backup');
    expect(decoded['schemaVersion'], TournamentDatabase.schemaVersion);

    final result = await target.repo.importBackup(
      TournamentBackup.parse(json),
      const {},
    );
    expect(result.imported, 4);
    expect(await target.snapshot(), await source.snapshot());
  });

  test('backups cover every table and column of the schema', () async {
    await fillSource();
    final db = await source.database.database;
    final tables = [
      for (final row in await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata' "
        'ORDER BY name',
      ))
        row['name'] as String,
    ];
    final exported = (await source.repo.exportBackup())['tournaments']! as List;
    final sections = <String, Set<String>>{};
    for (final cup in exported.cast<Map<String, Object?>>()) {
      for (final MapEntry(:key, :value) in cup.entries) {
        for (final row in (value as List).cast<Map<String, Object?>>()) {
          (sections[key] ??= {}).addAll(row.keys);
        }
      }
    }
    // A new migration must extend the backup, or its data would be lost.
    expect(sections.keys.toList()..sort(), tables);
    for (final table in tables) {
      final columns = {
        for (final column in await db.rawQuery('PRAGMA table_info($table)'))
          column['name'] as String,
      }..remove('tournament_id');
      expect(sections[table], columns, reason: table);
    }
  });

  test('an imported chess tournament continues with the next round', () async {
    await fillSource();
    await target.repo.importBackup(await backupOf(source), const {});
    final cup = (await target.repo.readAll()).singleWhere((c) => c.chess);
    final controller = ChessController(
      store: target.store,
      tournamentId: cup.id!,
    );
    await controller.load();
    expect(controller.generatedRounds, 2);
    expect(await controller.generateNextRound(), isNull);
    expect(controller.generatedRounds, 3);
    controller.dispose();
  });

  group('existing competitions', () {
    late CompetitionPreview mine;
    late List<Object?> before;

    setUp(() async {
      await fillSource();
      // The target has its own "Friday Cup" (different results) and another
      // competition the import must never touch.
      mine = await league(target.repo, ' friday cup ', finish: true);
      await league(target.repo, 'Mine Only');
      before = await target.snapshot();
    });

    test('are skipped by default', () async {
      final backup = await backupOf(source);
      final result = await target.repo.importBackup(backup, const {});
      expect((result.imported, result.skipped, result.replaced), (3, 1, 0));
      final after = await target.snapshot();
      expect(after.take(2), before, reason: 'existing rows are unchanged');
      expect((await target.repo.readAll()).map((c) => c.name), [
        'friday cup',
        'Mine Only',
        'Old Cup',
        'Billiards',
        'Club Swiss',
      ]);
    });

    test('keep both renames the imported copy', () async {
      final backup = await backupOf(source);
      final index = backup.tournaments.indexWhere(
        (t) => t.name == 'Friday Cup',
      );
      await target.repo.importBackup(backup, {
        index: BackupConflictChoice.keepBoth,
      });
      final all = await target.repo.readAll();
      expect(all.take(2).map((c) => c.id), [mine.id, isNotNull]);
      expect((await target.snapshot()).take(2), before);
      expect(all.map((c) => c.name), contains('Friday Cup (imported)'));
    });

    test('replace swaps only the matching competition', () async {
      final backup = await backupOf(source);
      final index = backup.tournaments.indexWhere(
        (t) => t.name == 'Friday Cup',
      );
      final result = await target.repo.importBackup(backup, {
        index: BackupConflictChoice.replace,
      });
      expect((result.imported, result.skipped, result.replaced), (4, 0, 1));
      final all = await target.repo.readAll();
      expect(all.where((c) => c.id == mine.id), isEmpty);
      expect(all.map((c) => c.name), [
        'Mine Only',
        'Friday Cup',
        'Old Cup',
        'Billiards',
        'Club Swiss',
      ]);
      // The other competition is untouched; the replacement equals the backup.
      expect((await target.snapshot()).first, before[1]);
      expect((await target.snapshot())[1], (await source.snapshot()).first);
    });
  });

  group('damaged files', () {
    Future<Map<String, Object?>> exported() async {
      await fillSource();
      return jsonDecode(jsonEncode(await source.repo.exportBackup()))
          as Map<String, Object?>;
    }

    Map<String, Object?> cup(Map<String, Object?> json, String name) =>
        (json['tournaments'] as List).cast<Map<String, Object?>>().singleWhere(
          (t) => ((t['tournaments'] as List).single as Map)['name'] == name,
        );

    Matcher message(String text) => throwsA(
      isA<BackupFormatException>().having(
        (e) => e.message,
        'message',
        contains(text),
      ),
    );

    test('are rejected before anything is written', () async {
      final json = await exported();
      expect(() => TournamentBackup.parse('not json'), message('not a'));
      expect(() => TournamentBackup.parse('{"a":1}'), message('not a'));
      expect(
        () =>
            TournamentBackup.parse(jsonEncode({...json, 'schemaVersion': 99})),
        message('newer version'),
      );

      final dangling = jsonDecode(jsonEncode(json)) as Map<String, Object?>;
      ((cup(dangling, 'Friday Cup')['match_participants'] as List).first
              as Map)['player_id'] =
          999;
      expect(
        () => TournamentBackup.parse(jsonEncode(dangling)),
        message('match_participants.player_id refers to a missing row'),
      );

      final injected = jsonDecode(jsonEncode(json)) as Map<String, Object?>;
      ((cup(injected, 'Friday Cup')['players'] as List).first
              as Map)['id); DROP TABLE players; --'] =
          1;
      expect(
        () => TournamentBackup.parse(jsonEncode(injected)),
        message('unknown column'),
      );

      final chessless = jsonDecode(jsonEncode(json)) as Map<String, Object?>;
      cup(chessless, 'Club Swiss')['chess_settings'] = <Object?>[];
      expect(
        () => TournamentBackup.parse(jsonEncode(chessless)),
        message('chess settings are missing'),
      );
    });

    Future<void> expectRollback(Map<String, Object?> json) async {
      final mine = await league(target.repo, 'Friday Cup');
      final before = await target.snapshot();
      final backup = TournamentBackup.parse(jsonEncode(json));
      // Replace is chosen, so a partial import would also lose "mine".
      final index = backup.tournaments.indexWhere(
        (t) => t.name == 'Friday Cup',
      );
      await expectLater(
        target.repo.importBackup(backup, {index: BackupConflictChoice.replace}),
        throwsA(isA<TournamentStorageException>()),
      );
      expect(await target.snapshot(), before);
      expect((await target.repo.readAll()).single.id, mine.id);
    }

    test('a constraint failure rolls the whole import back', () async {
      final json = await exported();
      // Scores and a winner side together break the match_results CHECK.
      final result =
          (cup(json, 'Billiards')['match_results'] as List).single as Map;
      result['home_score'] = 1;
      result['away_score'] = 0;
      await expectRollback(json);
    });

    test('an invalid chess history rolls the whole import back', () async {
      final json = await exported();
      // Passes every SQLite constraint, but rounds must be numbered 1, 2, …
      ((cup(json, 'Club Swiss')['chess_rounds'] as List).last
              as Map)['number'] =
          3;
      final backup = TournamentBackup.parse(jsonEncode(json));
      await expectLater(
        target.repo.importBackup(backup, const {}),
        throwsA(
          isA<TournamentStorageException>().having(
            (e) => e.cause,
            'cause',
            isA<BackupFormatException>(),
          ),
        ),
      );
      expect(await target.repo.readAll(), isEmpty);
    });
  });
}
