import 'dart:io';

import 'package:bracketup/app/theme/app_theme.dart';
import 'package:bracketup/data/tournament_database.dart';
import 'package:bracketup/data/tournament_repository.dart';
import 'package:bracketup/features/competition/presentation/competition_screen.dart';
import 'package:bracketup/features/competition/presentation/preview_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FixtureObservedRepository extends TournamentRepository {
  FixtureObservedRepository(super.database);
  Future<void>? generating;
  Future<MatchPreview>? saving;
  @override
  Future<void> generateFixtures(int id) =>
      generating = super.generateFixtures(id);
  @override
  Future<MatchPreview> saveMatch(int id, MatchPreview match) =>
      saving = super.saveMatch(id, match);
}

class FixtureObservedSession extends PreviewSession {
  FixtureObservedSession({required super.repository});
  Future<void>? pending;
  @override
  Future<void> manageFixtures(
    CompetitionPreview competition, {
    bool advance = false,
  }) => pending = super.manageFixtures(competition, advance: advance);
}

void main() {
  sqfliteFfiInit();
  for (final dark in [false, true]) {
    testWidgets(
      'generated fixtures enter real saved results in ${dark ? 'dark' : 'light'} theme',
      (tester) async {
        tester.view.physicalSize = const Size(1000, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        late Directory folder;
        late TournamentDatabase database;
        late FixtureObservedRepository repo;
        late FixtureObservedSession session;
        late CompetitionPreview cup;
        await tester.runAsync(() async {
          folder = await Directory.systemTemp.createTemp('phase4-ui-');
          database = TournamentDatabase(
            factory: databaseFactoryFfi,
            databasePath: '${folder.path}/cup.db',
          );
          repo = FixtureObservedRepository(database);
          cup = CompetitionPreview(
            name: 'Fixture Cup',
            game: 'Football',
            format: 'Round Robin',
            players: ['Ada', 'Ece', 'Can'],
          );
          await repo.create(cup);
          session = FixtureObservedSession(repository: repo);
        });
        addTearDown(() async {
          session.dispose();
          await database.close();
          await folder.delete(recursive: true);
        });
        Future<void> tap(String label) async {
          final target = find.text(label).last;
          await tester.ensureVisible(target);
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.dark : AppTheme.light,
            home: CompetitionScreen(
              session: session,
              competition: cup,
              initialTab: 1,
            ),
          ),
        );
        await tap('Generate Fixtures');
        expect(find.text('Generate fixtures?'), findsOneWidget);
        await tap('Generate');
        await tester.runAsync(() async {
          await session.pending;
        });
        await tester.pumpAndSettle();
        expect(cup.matches.length, 6);
        expect(find.text('Round 1 - bye'), findsOneWidget);
        final fixture = cup.matches.firstWhere((m) => m.status == 'scheduled');
        await tap('${fixture.home} vs ${fixture.away}');
        expect(find.text('Delete Match'), findsNothing);
        await tap('Edit Result');
        await tester.enterText(find.byType(TextFormField).at(0), '3');
        await tester.enterText(find.byType(TextFormField).at(1), '1');
        await tester.runAsync(() async {
          await tester.tap(find.text('Save Match'));
          await repo.saving;
        });
        await tester.pumpAndSettle();
        expect(find.text('View Fixtures'), findsOneWidget);
        await tester.runAsync(() async {
          final saved = (await repo.loadHistory(cup.id!))
              .singleWhere((m) => m.id == fixture.id);
          expect(saved.status, 'completed');
          expect(saved.homeScore, 3);
          expect(saved.roundNumber, fixture.roundNumber);
        });
        expect(tester.takeException(), isNull);
      },
    );
  }
}
