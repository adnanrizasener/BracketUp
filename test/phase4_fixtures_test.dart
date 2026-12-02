import 'dart:io';

import 'package:bracketup/data/fixture_schedule.dart';
import 'package:bracketup/data/standings.dart';
import 'package:bracketup/data/tournament.dart';
import 'package:bracketup/data/tournament_database.dart';
import 'package:bracketup/data/tournament_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory folder;
  late TournamentDatabase database;
  late TournamentRepository repo;
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('phase4-');
    database = TournamentDatabase(
      factory: databaseFactoryFfi,
      databasePath: '${folder.path}/cup.db',
    );
    repo = TournamentRepository(database);
  });
  tearDown(() async {
    await database.close();
    await folder.delete(recursive: true);
  });
  Future<void> reopen() async {
    await database.close();
    database = TournamentDatabase(
      factory: databaseFactoryFfi,
      databasePath: '${folder.path}/cup.db',
    );
    repo = TournamentRepository(database);
  }

  Future<CompetitionPreview> create(
    int count, {
    String format = 'League',
    int teamSize = 1,
    String game = 'Football',
  }) async {
    final cup = CompetitionPreview(
      name: 'Cup',
      game: game,
      format: format,
      teamSize: teamSize,
      players: List.generate(count, (i) => 'Player $i'),
    );
    await repo.create(cup);
    return cup;
  }

  MatchPreview score(MatchPreview m, {int home = 2, int away = 0}) =>
      MatchPreview(
        id: m.id,
        home: m.home,
        away: m.away,
        homePlayerIds: m.homePlayerIds,
        awayPlayerIds: m.awayPlayerIds,
        homeScore: home,
        awayScore: away,
        date: '2026-11-03T10:00:00Z',
      );
  final fails = throwsA(isA<TournamentStorageException>());

  for (final count in [2, 3, 4, 5, 6, 7, 8]) {
    test(
      'league $count participants: unique pairings, rounds and persisted byes',
      () async {
        final cup = await create(count);
        await repo.generateFixtures(cup.id!);
        final first = await repo.loadHistory(cup.id!);
        final played = first.where((m) => m.status != 'bye').toList();
        expect(played.length, count * (count - 1) ~/ 2);
        final pairs = played.map((m) {
          final ids = [...m.homePlayerIds, ...m.awayPlayerIds]..sort();
          return ids.join(':');
        }).toSet();
        expect(pairs.length, played.length);
        final rounds = first.map((m) => m.roundNumber).toSet();
        expect(rounds.length, count.isEven ? count - 1 : count);
        for (final round in rounds) {
          final members = first
              .where((m) => m.roundNumber == round)
              .expand((m) => [...m.homePlayerIds, ...m.awayPlayerIds])
              .toList();
          expect(members.length, count);
          expect(members.toSet().length, count);
        }
        expect(
          first.where((m) => m.status == 'bye').length,
          count.isOdd ? count : 0,
        );
        await expectLater(repo.generateFixtures(cup.id!), fails);
        await reopen();
        final restored = (await repo.read(cup.id!))!;
        expect(restored.matches.map((m) => m.id), first.map((m) => m.id));
        expect(
          restored.matches.map((m) => m.status),
          first.map((m) => m.status),
        );
        expect(calculateStandings(restored).every((r) => r.played == 0), true);
      },
    );
  }
  test(
    'pure schedules are deterministic and 2v2 uses complete fixed teams',
    () async {
      final teams = fixtureTeams(List.generate(8, (i) => i), 2);
      String signature() =>
          leagueSchedule(teams)
              .map((m) => '${m.round}:${m.slot}:${m.home}:${m.away}')
              .join('|');
      expect(signature(), signature());
      final cup = await create(8, teamSize: 2);
      await repo.generateFixtures(cup.id!);
      expect((await repo.loadHistory(cup.id!)).length, 6);
      final bad = await create(5, teamSize: 2);
      await expectLater(repo.generateFixtures(bad.id!), fails);
      expect(await repo.loadHistory(bad.id!), isEmpty);
    },
  );
  test(
    'fixture scoring, deletion protection, roster lock and archive',
    () async {
      final cup = await create(3);
      await repo.generateFixtures(cup.id!);
      await expectLater(repo.addPlayer(cup.id!, 'Late'), fails);
      final first = (await repo.loadHistory(cup.id!))
          .firstWhere((m) => m.status == 'scheduled');
      await expectLater(repo.deleteMatch(cup.id!, first.id!), fails);
      final saved = await repo.saveMatch(cup.id!, score(first));
      expect(saved.roundNumber, first.roundNumber);
      expect(calculateStandings((await repo.read(cup.id!))!).first.points, 3);
      await repo.saveMatch(cup.id!, score(first, home: 0, away: 2));
      expect(
        calculateStandings((await repo.read(cup.id!))!).first.player.id,
        first.awayPlayerIds.single,
      );
      for (final match in await repo.loadHistory(cup.id!)) {
        if (match.status == 'scheduled') {
          await repo.saveMatch(cup.id!, score(match));
        }
      }
      final loaded = (await repo.read(cup.id!))!;
      loaded.finished = true;
      await repo.update(loaded);
      await reopen();
      final archived = (await repo.read(cup.id!))!;
      expect(finalChampion(archived), isNotNull);
      await expectLater(repo.generateFixtures(cup.id!), fails);
      await expectLater(repo.saveMatch(cup.id!, score(first)), fails);
    },
  );
  for (final count in [2, 3, 5, 6, 7, 8]) {
    test(
      'knockout $count participants advance with byes and survive restart',
      () async {
        final cup = await create(count, format: 'Knockout');
        await repo.generateFixtures(cup.id!);
        await expectLater(repo.advanceKnockout(cup.id!), fails);
        var actualMatches = 0;
        while (true) {
          final history = await repo.loadHistory(cup.id!);
          final round = history.last.roundNumber;
          final current = history.where((m) => m.roundNumber == round).toList();
          for (final match in current) {
            if (match.status == 'scheduled') {
              await repo.saveMatch(cup.id!, score(match));
              actualMatches++;
            }
          }
          if (current.length == 1) break;
          await repo.advanceKnockout(cup.id!);
          await reopen();
        }
        expect(actualMatches, count - 1);
        await expectLater(repo.advanceKnockout(cup.id!), fails);
        final loaded = (await repo.read(cup.id!))!;
        loaded.finished = true;
        await repo.update(loaded);
        await reopen();
        expect(finalChampion((await repo.read(cup.id!))!), isNotNull);
        await expectLater(repo.advanceKnockout(cup.id!), fails);
      },
    );
  }
  test(
    'knockout rejects ties, early finish, upstream conflicts and duplicates',
    () async {
      final cup = await create(4, format: 'Knockout');
      await repo.generateFixtures(cup.id!);
      final first = await repo.loadHistory(cup.id!);
      await expectLater(
        repo.saveMatch(cup.id!, score(first.first, home: 1, away: 1)),
        fails,
      );
      for (final m in first) {
        await repo.saveMatch(cup.id!, score(m));
      }
      cup.finished = true;
      await expectLater(repo.update(cup), fails);
      cup.finished = false;
      await repo.advanceKnockout(cup.id!);
      final finalMatch = (await repo.loadHistory(cup.id!)).last;
      await repo.saveMatch(cup.id!, score(finalMatch));
      await expectLater(
        repo.saveMatch(cup.id!, score(first.first, home: 0, away: 4)),
        fails,
      );
      // A score correction that keeps the winner preserves downstream assignments.
      await repo.saveMatch(cup.id!, score(first.first, home: 5, away: 1));
      expect((await repo.loadHistory(cup.id!)).last.homeScore, 2);
      await expectLater(repo.generateFixtures(cup.id!), fails);
      expect((await repo.loadHistory(cup.id!)).length, 3);
    },
  );
  test('manual formats and chess do not receive sports fixtures', () async {
    for (final format in ['Free Play', 'Season Tracker', 'Swiss']) {
      final cup = await create(
        4,
        format: format,
        game: format == 'Swiss' ? 'Chess' : 'Custom Game',
      );
      await expectLater(repo.generateFixtures(cup.id!), fails);
      expect(await repo.loadHistory(cup.id!), isEmpty);
    }
  });
  test(
    'existing manual matches prevent generation without changing results',
    () async {
      final cup = await create(2);
      final manual = MatchPreview(
        home: '',
        away: '',
        homePlayerIds: [cup.playerRecords.first.id],
        awayPlayerIds: [cup.playerRecords.last.id],
        homeScore: 3,
        awayScore: 1,
        date: '2026-11-03T10:00:00Z',
      );
      final saved = await repo.saveMatch(cup.id!, manual);
      await expectLater(repo.generateFixtures(cup.id!), fails);
      final loaded = (await repo.read(cup.id!))!;
      expect(loaded.matches.single.id, saved.id);
      expect(loaded.matches.single.roundNumber, isNull);
      expect(calculateStandings(loaded).first.points, 3);
    },
  );
  test('v2 to v3 additive migration preserves IDs, participants, results and standings', () async {
    await database.close();
    final old = await databaseFactoryFfi.openDatabase(
      '${folder.path}/cup.db',
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, version) async {
          final schema = await File('test/fixtures/schema_v2.sql')
              .readAsString();
          for (final statement in schema.split(';')) {
            if (statement.trim().isNotEmpty) await db.execute(statement);
          }
        },
      ),
    );
    final original = CompetitionPreview(
      name: 'Existing',
      game: 'Football',
      format: 'League',
      players: ['Ada', 'Ece'],
    );
    await old.insert('tournaments', {'id': 91, ...original.toMap()});
    for (final entry in [(501, 'Ada'), (502, 'Ece')]) {
      await old.insert('players', {
        'id': entry.$1,
        'tournament_id': 91,
        'name': entry.$2,
        'name_key': entry.$2.toLowerCase(),
      });
    }
    await old.insert('matches', {
      'id': 301,
      'tournament_id': 91,
      'status': 'completed',
      'played_at': '2026-11-03T10:00:00Z',
    });
    for (var side = 0; side < 2; side++) {
      await old.insert('match_participants', {
        'match_id': 301,
        'tournament_id': 91,
        'player_id': 501 + side,
        'side': side,
        'position': 0,
      });
    }
    await old.insert('match_results', {
      'match_id': 301,
      'tournament_id': 91,
      'home_score': 5,
      'away_score': 2,
    });
    await old.close();
    await reopen();
    final loaded = (await repo.read(91))!;
    expect(loaded.players, ['Ada', 'Ece']);
    expect(loaded.matches.single.id, 301);
    expect(loaded.matches.single.homePlayerIds, [501]);
    expect(loaded.matches.single.homeScore, 5);
    expect(loaded.matches.single.roundNumber, isNull);
    expect(calculateStandings(loaded).first.points, 3);
    expect(
      await (await database.database).getVersion(),
      TournamentDatabase.schemaVersion,
    );
    expect(
      await (await database.database).rawQuery('PRAGMA foreign_key_check'),
      isEmpty,
    );
    await reopen();
    expect((await repo.read(91))!.matches.single.id, 301);
  });

  test(
    'failed multi-fixture generation rolls back and can be retried',
    () async {
      final cup = await create(4);
      final db = await database.database;
      await db.execute(
        "CREATE TRIGGER fail_fixture BEFORE INSERT ON matches WHEN NEW.fixture_slot = 1 BEGIN SELECT RAISE(ABORT, 'simulated fixture failure'); END",
      );
      await expectLater(repo.generateFixtures(cup.id!), fails);
      expect(await repo.loadHistory(cup.id!), isEmpty);
      expect(await db.query('match_participants'), isEmpty);
      await db.execute('DROP TRIGGER fail_fixture');
      await repo.generateFixtures(cup.id!);
      expect((await repo.loadHistory(cup.id!)).length, 6);
    },
  );

  test(
    'winner-only knockout saves explicit outcomes and carries bye winner',
    () async {
      final cup = await create(3, format: 'Knockout', game: 'Custom Game');
      cup.winnerOnly = true;
      await repo.update(cup);
      await repo.generateFixtures(cup.id!);
      final first = await repo.loadHistory(cup.id!);
      final bye = first.singleWhere((m) => m.status == 'bye');
      final match = first.singleWhere((m) => m.status == 'scheduled');
      await repo.saveMatch(
        cup.id!,
        MatchPreview(
          id: match.id,
          home: '',
          away: '',
          homePlayerIds: match.homePlayerIds,
          awayPlayerIds: match.awayPlayerIds,
          winnerSide: 1,
          date: '2026-11-03T10:00:00Z',
        ),
      );
      await repo.advanceKnockout(cup.id!);
      final finalMatch = (await repo.loadHistory(cup.id!)).last;
      expect(finalMatch.homePlayerIds, bye.homePlayerIds);
      expect(finalMatch.awayPlayerIds, match.awayPlayerIds);
      expect(finalMatch.homeScore, isNull);
      final stats = calculateStandings((await repo.read(cup.id!))!);
      expect(
        stats
            .singleWhere((r) => r.player.id == bye.homePlayerIds.single)
            .played,
        0,
      );
    },
  );
}
