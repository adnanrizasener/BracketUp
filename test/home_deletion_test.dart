import 'dart:io';

import 'package:bracketup/app/theme/theme_controller.dart';
import 'package:bracketup/app/theme/app_theme.dart';
import 'package:bracketup/data/tournament_database.dart';
import 'package:bracketup/data/tournament_repository.dart';
import 'package:bracketup/features/competition/presentation/competition_screen.dart';
import 'package:bracketup/features/competition/presentation/preview_session.dart';
import 'package:bracketup/features/home/home_screen.dart';
import 'package:bracketup/features/home/archive_screen.dart';
import 'package:bracketup/shared/widgets/app_scaffold.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _ObservedSession extends PreviewSession {
  _ObservedSession({required super.repository});

  Future<void>? deletion;
  int deleteCalls = 0;

  @override
  Future<void> deleteCompetition(int id) {
    deleteCalls++;
    return deletion = super.deleteCompetition(id);
  }

  @override
  Future<void> deleteArchivedCompetition(int id) {
    deleteCalls++;
    return deletion = super.deleteArchivedCompetition(id);
  }
}

void main() {
  sqfliteFfiInit();

  for (final inArchive in [false, true]) {
    testWidgets(
      '${inArchive ? 'archive' : 'home'} selects one competition, confirms deletion and handles rollback',
      (tester) async {
        tester.view.physicalSize = const Size(400, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final theme = ThemeController();
        addTearDown(theme.dispose);
        late Directory folder;
        late TournamentDatabase database;
        late TournamentRepository repository;
        late _ObservedSession session;
        late CompetitionPreview target;
        late CompetitionPreview other;
        late CompetitionPreview unaffected;

        TournamentDatabase openDatabase() => TournamentDatabase(
          factory: databaseFactoryFfi,
          databasePath: '${folder.path}/test.db',
        );

        await tester.runAsync(() async {
          folder = await Directory.systemTemp.createTemp('bracketup-delete-');
          database = openDatabase();
          repository = TournamentRepository(database);

          Future<CompetitionPreview> create(
            String name, {
            bool finish = false,
          }) async {
            final cup = CompetitionPreview(
              name: name,
              game: 'Football',
              format: 'Round Robin',
              teamSize: 2,
              players: ['Ada', 'Ece', 'Ali', 'Can', 'Pat', 'Sam'],
            );
            await repository.create(cup);
            await repository.generateFixtures(cup.id!);
            final fixtures = await repository.loadHistory(cup.id!);
            for (final match in fixtures.where(
              (m) => m.status == 'scheduled',
            )) {
              await repository.saveMatch(
                cup.id!,
                MatchPreview(
                  id: match.id,
                  home: match.home,
                  away: match.away,
                  homePlayerIds: match.homePlayerIds,
                  awayPlayerIds: match.awayPlayerIds,
                  homeScore: 2,
                  awayScore: 1,
                  date: '2026-10-30T12:00:00Z',
                ),
              );
            }
            if (finish) {
              cup.finished = true;
              await repository.update(cup);
            }
            return cup;
          }

          target = await create('Delete Cup', finish: inArchive);
          other = await create('Keep Cup', finish: inArchive);
          unaffected = await create('Unaffected Cup', finish: !inArchive);
          session = _ObservedSession(repository: repository);
          await session.load();
        });
        addTearDown(() async {
          session.dispose();
          await database.close();
          await folder.delete(recursive: true);
        });

        Widget home() => MaterialApp(
          theme: inArchive ? AppTheme.dark : AppTheme.light,
          home: inArchive
              ? ArchiveScreen(session: session)
              : HomeScreen(session: session, themeController: theme),
        );
        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        final delete = find.widgetWithText(TextButton, 'Delete');
        final confirm = find.widgetWithText(FilledButton, 'Delete');
        bool deleteEnabled() =>
            tester.widget<TextButton>(delete).onPressed != null;
        ChoiceCard card(String name) =>
            tester.widget<ChoiceCard>(find.widgetWithText(ChoiceCard, name));

        await tester.pumpWidget(home());
        expect(deleteEnabled(), isFalse);
        await tap(find.text('Delete Cup'));
        expect(find.byType(CompetitionScreen), findsOneWidget);
        if (inArchive) expect(find.text('Final Results'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        if (inArchive) {
          // Final Results returns to the read-only overview before the archive.
          expect(find.text('Delete Cup'), findsOneWidget);
          await tester.pageBack();
          await tester.pumpAndSettle();
        }

        await tap(find.byTooltip('Select Delete Cup'));
        expect(find.byType(CompetitionScreen), findsNothing);
        expect(card('Delete Cup').selected, isTrue);
        expect(deleteEnabled(), isTrue);
        await tap(find.text('Keep Cup'));
        expect(card('Keep Cup').selected, isTrue);
        expect(card('Delete Cup').selected, isNot(true));
        await tap(find.byTooltip('Deselect Keep Cup'));
        expect(deleteEnabled(), isFalse);

        await tap(find.byTooltip('Select Delete Cup'));
        await tap(delete);
        expect(
          find.text(
            inArchive ? 'Delete Archived Competition?' : 'Delete Competition?',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('"Delete Cup"'), findsOneWidget);
        if (inArchive) {
          expect(
            find.textContaining('standings, and final results'),
            findsOneWidget,
          );
        }
        await tap(find.text('Cancel'));
        expect(session.deleteCalls, 0);
        expect(card('Delete Cup').selected, isTrue);

        const tables = [
          'players',
          'matches',
          'match_participants',
          'match_results',
        ];
        late Map<String, List<Map<String, Object?>>> before;
        await tester.runAsync(() async {
          final db = await database.database;
          before = {for (final table in tables) table: await db.query(table)};
          expect(before.values.every((rows) => rows.isNotEmpty), isTrue);
          await db.execute(
            '''CREATE TRIGGER reject_delete BEFORE DELETE ON tournaments
        BEGIN SELECT RAISE(ABORT, 'simulated delete failure'); END''',
          );
        });

        await tester.runAsync(() async {
          await tap(delete);
          await tester.tap(confirm);
          await tester.pump();
          await expectLater(
            session.deletion!,
            throwsA(isA<TournamentStorageException>()),
          );
          final db = await database.database;
          expect(await repository.read(target.id!), isNotNull);
          for (final table in tables) {
            expect(await db.query(table), before[table]);
          }
          await db.execute('DROP TRIGGER reject_delete');
          if (inArchive) {
            await expectLater(
              repository.deleteArchived(unaffected.id!),
              throwsA(isA<TournamentStorageException>()),
            );
            await expectLater(
              repository.addPlayer(target.id!, 'New Player'),
              throwsA(isA<TournamentStorageException>()),
            );
            final stored = (await repository.read(target.id!))!;
            stored.name = 'Changed';
            await expectLater(
              repository.update(stored),
              throwsA(isA<TournamentStorageException>()),
            );
          } else {
            await expectLater(
              repository.delete(unaffected.id!, activeOnly: true),
              throwsA(isA<TournamentStorageException>()),
            );
          }
          for (final table in tables) {
            expect(await db.query(table), before[table]);
          }
        });
        await tester.pumpAndSettle();
        expect(
          find.text('Could not delete competition. Please try again.'),
          findsOneWidget,
        );
        expect(card('Delete Cup').selected, isTrue);

        await tester.runAsync(() async {
          await tap(delete);
          await tester.tap(confirm);
          await tester.pump();
          await session.deletion!;
        });
        await tester.pumpAndSettle();
        expect(find.text('Competition deleted.'), findsOneWidget);
        expect(find.text('Delete Cup'), findsNothing);
        expect(find.text('Keep Cup'), findsOneWidget);
        expect(deleteEnabled(), isFalse);
        expect(session.deleteCalls, 2);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() async {
          session.dispose();
          await database.close();
          database = openDatabase();
          repository = TournamentRepository(database);
          session = _ObservedSession(repository: repository);
          await session.load();
          expect(session.loadError, isNull);
          expect(session.competitions.map((cup) => cup.id), [
            other.id,
            unaffected.id,
          ]);
          expect(session.competitions.last.finished, !inArchive);
          final db = await database.database;
          for (final table in tables) {
            expect(
              await db.query(table),
              before[table]!
                  .where((row) => row['tournament_id'] != target.id)
                  .toList(),
            );
          }
          expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
        });
        await tester.pumpWidget(home());
        expect(find.text('Delete Cup'), findsNothing);
        await tap(find.byTooltip('Select Keep Cup'));
        await tester.runAsync(() async {
          await tap(delete);
          await tester.tap(confirm);
          await tester.pump();
          await session.deletion!;
        });
        await tester.pumpAndSettle();
        expect(deleteEnabled(), isFalse);
        if (inArchive) {
          expect(find.text('No archived competitions yet.'), findsOneWidget);
          expect(session.competitions.single.id, unaffected.id);
        } else {
          expect(find.textContaining('No competitions yet.'), findsOneWidget);
          await tap(find.text('Completed'));
          expect(find.text('Unaffected Cup'), findsOneWidget);
        }
      },
    );
  }
}
