import 'dart:io';

import 'package:bracketup/data/tournament_database.dart';
import 'package:bracketup/data/tournament_repository.dart';
import 'package:bracketup/data/tournament.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bracketup/features/competition/presentation/preview_session.dart'
    show PreviewSession;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory folder;
  late TournamentDatabase database;
  late TournamentRepository repository;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('bracketup-storage-');
    database = TournamentDatabase(
      factory: databaseFactoryFfi,
      databasePath: '${folder.path}/tournaments.db',
    );
    repository = TournamentRepository(database);
  });
  tearDown(() async {
    await database.close();
    await folder.delete(recursive: true);
  });

  CompetitionPreview tournament() => CompetitionPreview(
    name: '\u0130stanbul Cup',
    game: 'Custom Game',
    format: 'League',
    teamSize: 2,
    players: ['Ada', 'Ece', 'Ali', 'Can'],
    winnerOnly: true,
    showStats: false,
    winPoints: '5',
    drawPoints: '2',
    lossPoints: '1',
  );

  test(
    'all configuration fields and stable ID survive closing and reopening',
    () async {
      expect(await repository.readAll(), isEmpty);
      final original = tournament();
      await repository.create(original);
      final id = original.id!;
      await database.close();
      database = TournamentDatabase(
        factory: databaseFactoryFfi,
        databasePath: '${folder.path}/tournaments.db',
      );
      repository = TournamentRepository(database);
      final saved = (await repository.readAll()).single;
      expect(saved.id, id);
      expect(saved.toMap(), original.toMap());
      expect(
        (await database.database).getVersion(),
        completion(TournamentDatabase.schemaVersion),
      );
      expect(saved.referenceData, isFalse);
    },
  );

  test(
    'CRUD uses IDs independently of list position and duplicate names',
    () async {
      final first = tournament();
      final second = tournament();
      await repository.create(first);
      await repository.create(second);
      expect(first.id, isNot(second.id));
      first.name = 'Renamed';
      first.finished = true;
      await repository.update(first);
      expect((await repository.read(first.id!))!.name, 'Renamed');
      expect((await repository.read(first.id!))!.finished, isTrue);
      await repository.delete(first.id!);
      expect(await repository.read(first.id!), isNull);
      expect((await repository.readAll()).single.id, second.id);
      final third = tournament();
      await repository.create(third);
      expect(third.id, greaterThan(second.id!));
    },
  );

  test(
    'fresh application session loads previously created tournaments',
    () async {
      final firstSession = PreviewSession(repository: repository);
      await firstSession.load();
      final original = tournament();
      await firstSession.create(original);
      final immediatelySaved = (await repository.read(original.id!))!;
      expect(immediatelySaved.finished, isFalse);
      expect(immediatelySaved.players, original.players);
      firstSession.dispose();
      await database.close();
      final reopenedSession = PreviewSession(repository: repository);
      await reopenedSession.load();
      expect(reopenedSession.loadError, isNull);
      expect(reopenedSession.competitions.single.id, original.id);
      expect(reopenedSession.competitions.single.finished, isFalse);
      expect(reopenedSession.competitions.single.toMap(), original.toMap());
      reopenedSession.dispose();
    },
  );

  test('invalid writes report errors without inserting duplicates', () async {
    final item = tournament();
    await expectLater(
      repository.update(item),
      throwsA(isA<TournamentStorageException>()),
    );
    await repository.create(item);
    await expectLater(
      repository.create(item),
      throwsA(isA<TournamentStorageException>()),
    );
    expect(await repository.readAll(), hasLength(1));
    await repository.delete(item.id!);
    await expectLater(
      repository.update(item),
      throwsA(isA<TournamentStorageException>()),
    );
  });
}
