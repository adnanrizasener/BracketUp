import 'dart:io';

import 'package:bracketup/app/theme/app_theme.dart';
import 'package:bracketup/app/theme/theme_controller.dart';
import 'package:bracketup/data/tournament.dart';
import 'package:bracketup/data/tournament_database.dart';
import 'package:bracketup/data/tournament_repository.dart';
import 'package:bracketup/features/competition/presentation/preview_session.dart'
    show PreviewSession;
import 'package:bracketup/features/home/home_screen.dart';
import 'package:bracketup/shared/widgets/app_scaffold.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Keeps the widget test synchronized with real disk IO, without timed sleeps.
class ObservedRepository extends TournamentRepository {
  ObservedRepository(super.database);
  Future<MatchPreview>? pending;
  Future<TournamentPlayer>? adding;
  @override
  Future<TournamentPlayer> addPlayer(int tournamentId, String name) =>
      adding = super.addPlayer(tournamentId, name);
  int saveCalls = 0;
  @override
  Future<MatchPreview> saveMatch(int tournamentId, MatchPreview match) {
    saveCalls++;
    return pending = super.saveMatch(tournamentId, match);
  }
}

Future<void> tap(WidgetTester tester, String text) async {
  final target = find.text(text).last;
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  sqfliteFfiInit();
  testWidgets(
    'match save and edit update SQLite history and standings through existing screens',
    (tester) async {
      late Directory folder;
      late TournamentDatabase database;
      late ObservedRepository repository;
      late PreviewSession session;
      final theme = ThemeController();
      addTearDown(theme.dispose);
      await tester.runAsync(() async {
        folder = await Directory.systemTemp.createTemp('bracketup-flow-');
        database = TournamentDatabase(
          factory: databaseFactoryFfi,
          databasePath: '${folder.path}/bracketup.db',
        );
        repository = ObservedRepository(database);
        await repository.create(
          CompetitionPreview(
            name: 'Stored League',
            game: 'Football',
            format: 'League',
            players: ['Ada', 'Ece'],
          ),
        );
        session = PreviewSession(repository: repository);
        await session.load();
      });
      addTearDown(() async {
        session.dispose();
        await database.close();
        await folder.delete(recursive: true);
      });
      Widget home() => MaterialApp(
        theme: AppTheme.light,
        home: HomeScreen(session: session, themeController: theme),
      );
      await tester.pumpWidget(home());
      await tap(tester, 'Stored League');
      await tap(tester, '+ Add Match');
      await tap(tester, 'Next');
      await tester.enterText(find.byType(TextFormField).at(0), '4');
      await tester.enterText(find.byType(TextFormField).at(1), '1');
      await tester.runAsync(() async {
        await (await database.database).execute(
          '''CREATE TRIGGER reject_result
          BEFORE INSERT ON match_results BEGIN SELECT RAISE(ABORT, 'simulated write failure'); END''',
        );
        await tester.tap(find.text('Save Match'));
        await expectLater(
          repository.pending,
          throwsA(isA<TournamentStorageException>()),
        );
      });
      await tester.pumpAndSettle();
      expect(find.text('Match Result'), findsOneWidget);
      expect(session.competitions.single.matches, isEmpty);
      expect(find.widgetWithText(TextFormField, '4'), findsOneWidget);
      await tester.runAsync(() async {
        expect(await (await database.database).query('matches'), isEmpty);
        await (await database.database).execute('DROP TRIGGER reject_result');
      });
      await tester.runAsync(() async {
        // Repeat the gesture before a rebuild: only one write may begin.
        await tester.tap(find.text('Save Match'));
        await tester.tap(find.text('Save Match'));
        await repository.pending;
      });
      await tester.pumpAndSettle();
      expect(repository.saveCalls, 2);
      expect(session.competitions.single.matches, hasLength(1));
      await tap(tester, 'Standings');
      var table = tester.widget<AppTable>(find.byType(AppTable));
      expect(table.rows.first, ['1 Ada', '1', '1', '0', '3']);
      await tap(tester, 'Matches');
      await tap(tester, 'Ada vs Ece');
      await tap(tester, 'Edit Result');
      expect(find.widgetWithText(TextFormField, '4'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).at(0), '0');
      await tester.runAsync(() async {
        await tester.tap(find.text('Save Match'));
        await repository.pending;
      });
      await tester.pumpAndSettle();
      expect(repository.saveCalls, 3);
      await tap(tester, 'Standings');
      table = tester.widget<AppTable>(find.byType(AppTable));
      expect(table.rows.first, ['1 Ece', '1', '1', '0', '3']);
      await tap(tester, 'Players');
      await tap(tester, '+ Add Player');
      await tester.enterText(find.byType(TextFormField).last, 'Veli');
      await tap(tester, 'Add');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.runAsync(() async {
        await repository.adding;
      });
      await tester.pumpAndSettle();
      expect(find.text('Veli'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        session.dispose();
        await database.close();
        database = TournamentDatabase(
          factory: databaseFactoryFfi,
          databasePath: '${folder.path}/bracketup.db',
        );
        repository = ObservedRepository(database);
        session = PreviewSession(repository: repository);
        await session.load();
      });
      await tester.pumpWidget(home());
      await tap(tester, 'Stored League');
      expect(find.text('0\u20131'), findsOneWidget);
      await tap(tester, 'Matches');
      expect(find.text('Ada vs Ece'), findsOneWidget);
      expect(find.text('0\u20131'), findsOneWidget);
      await tap(tester, 'Standings');
      table = tester.widget<AppTable>(find.byType(AppTable));
      expect(table.rows.first, ['1 Ece', '1', '1', '0', '3']);
      await tap(tester, 'Players');
      expect(find.text('Veli'), findsOneWidget);
      expect(find.text('3 participants'), findsOneWidget);
    },
  );
}
