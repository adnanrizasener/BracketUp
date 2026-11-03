import 'dart:io';

import 'package:bracketup/data/tournament_database.dart';
import 'package:bracketup/data/tournament_repository.dart';
import 'package:bracketup/data/standings.dart';
import 'package:bracketup/features/competition/presentation/preview_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory folder;
  late TournamentDatabase db;
  late TournamentRepository repo;
  late CompetitionPreview cup;
  Future<void> reopen() async {
    await db.close();
    db = TournamentDatabase(
      factory: databaseFactoryFfi,
      databasePath: '${folder.path}/cup.db',
    );
    repo = TournamentRepository(db);
  }

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('phase3-');
    db = TournamentDatabase(
      factory: databaseFactoryFfi,
      databasePath: '${folder.path}/cup.db',
    );
    repo = TournamentRepository(db);
    cup = CompetitionPreview(
      name: 'Cup',
      game: 'Custom Game',
      format: 'League',
      players: ['Ada', 'Ece'],
    );
    await repo.create(cup);
  });
  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });
  MatchPreview match({
    int? id,
    int? home = 2,
    int? away = 0,
    String status = 'completed',
  }) => MatchPreview(
    id: id,
    home: 'Ada',
    away: 'Ece',
    homePlayerIds: [cup.playerRecords[0].id],
    awayPlayerIds: [cup.playerRecords[1].id],
    homeScore: home,
    awayScore: away,
    status: status,
    date: '2026-11-03T10:00:00Z',
  );
  final fails = throwsA(isA<TournamentStorageException>());
  test(
    'settings survive restart and invalid or incompatible edits roll back',
    () async {
      final session = PreviewSession(repository: repo);
      await session.updateDetails(
        cup,
        name: 'New name',
        winPoints: '5',
        drawPoints: '2',
        lossPoints: '1',
        showStats: false,
      );
      await reopen();
      final loaded = (await repo.read(cup.id!))!;
      expect(loaded.name, 'New name');
      expect(loaded.winPoints, '5');
      expect(loaded.showStats, false);
      await repo.saveMatch(cup.id!, match());
      loaded.winnerOnly = true;
      await expectLater(repo.update(loaded), fails);
      loaded.winnerOnly = false;
      loaded.winPoints = '-1';
      await expectLater(repo.update(loaded), fails);
      expect((await repo.read(cup.id!))!.winPoints, '5');
      session.dispose();
    },
  );
  test('editing keeps one match and deleting recalculates standings', () async {
    final saved = await repo.saveMatch(cup.id!, match());
    await repo.saveMatch(cup.id!, match(id: saved.id, home: 0, away: 4));
    var loaded = (await repo.read(cup.id!))!;
    expect(loaded.matches.single.id, saved.id);
    expect(calculateStandings(loaded).first.player.name, 'Ece');
    await repo.deleteMatch(cup.id!, saved.id!);
    loaded = (await repo.read(cup.id!))!;
    expect(loaded.matches, isEmpty);
    expect(
      calculateStandings(loaded).every((r) => r.played == 0 && r.points == 0),
      true,
    );
  });
  test(
    'archive survives restart and stale objects cannot alter finished data',
    () async {
      final saved = await repo.saveMatch(cup.id!, match());
      final stale = (await repo.read(cup.id!))!;
      cup.finished = true;
      await repo.update(cup);
      await reopen();
      final session = PreviewSession(repository: repo);
      await session.load();
      final archived = session.competitions.where((c) => c.finished).single;
      expect(session.competitions.where((c) => !c.finished), isEmpty);
      expect(finalChampion(archived)!.player.name, 'Ada');
      expect(archived.matches.single.id, saved.id);
      await expectLater(repo.update(stale), fails);
      await expectLater(repo.deleteMatch(cup.id!, saved.id!), fails);
      await expectLater(repo.saveMatch(cup.id!, match(id: saved.id)), fails);
      await expectLater(
        repo.renamePlayer(cup.id!, cup.playerRecords.first.id, 'Changed'),
        fails,
      );
      expect((await repo.read(cup.id!))!.finished, true);
      session.dispose();
    },
  );
  test('scheduled results cannot be finalized or produce a champion', () async {
    final saved = await repo.saveMatch(
      cup.id!,
      match(home: null, away: null, status: 'scheduled'),
    );
    expect(finalChampion((await repo.read(cup.id!))!), isNull);
    cup.finished = true;
    await expectLater(repo.update(cup), fails);
    expect((await repo.read(cup.id!))!.finished, false);
    await repo.deleteMatch(cup.id!, saved.id!);
    await repo.update(cup);
    expect(finalChampion((await repo.read(cup.id!))!), isNull);
  });
}
