import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bracketup/app/theme/app_theme.dart';
import 'package:bracketup/app/theme/theme_controller.dart';
import 'package:bracketup/data/tournament_database.dart';
import 'package:bracketup/data/tournament_repository.dart';
import 'package:bracketup/features/competition/presentation/preview_session.dart';
import 'package:bracketup/features/settings/backup_files.dart';
import 'package:bracketup/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeFiles extends BackupFiles {
  String? savedName;
  Uint8List? saved;
  Uint8List? toOpen;

  @override
  Future<bool> save(String fileName, Uint8List bytes) async {
    savedName = fileName;
    saved = bytes;
    return true;
  }

  @override
  Future<Uint8List?> open() async => toOpen;
}

/// Exposes the storage futures so the test can wait for real database I/O.
class _ObservedSession extends PreviewSession {
  _ObservedSession({required super.repository});
  Future<Object?>? pending;

  @override
  Future<String> exportBackup() {
    final future = super.exportBackup();
    pending = future;
    return future;
  }

  @override
  Future<BackupImportResult> importBackup(
    TournamentBackup backup,
    Map<int, BackupConflictChoice> choices,
  ) {
    final future = super.importBackup(backup, choices);
    pending = future;
    return future;
  }
}

void main() {
  sqfliteFfiInit();

  testWidgets('demo data has no backup section', (tester) async {
    final theme = ThemeController();
    addTearDown(theme.dispose);
    final session = PreviewSession.demo();
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(themeController: theme, session: session),
      ),
    );
    expect(find.text('Export backup'), findsNothing);
  });

  testWidgets(
    'export saves a backup; import asks about duplicates and keeps data',
    (tester) async {
      tester.view.physicalSize = const Size(412, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final theme = ThemeController();
      addTearDown(theme.dispose);
      final files = _FakeFiles();
      late Directory folder;
      late TournamentDatabase database;
      late _ObservedSession session;

      await tester.runAsync(() async {
        folder = await Directory.systemTemp.createTemp('bracketup-backup-ui-');
        database = TournamentDatabase(
          factory: databaseFactoryFfi,
          databasePath: '${folder.path}/ui.db',
        );
        session = _ObservedSession(repository: TournamentRepository(database));
        for (final name in ['Friday Cup', 'Chess Night']) {
          await session.create(
            CompetitionPreview(
              name: name,
              game: 'Football',
              format: 'Season Tracker',
              players: ['Ada', 'Ece'],
            ),
          );
        }
        await session.load();
      });
      addTearDown(() async {
        session.dispose();
        await tester.runAsync(() async {
          await database.close();
          await folder.delete(recursive: true);
        });
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: SettingsScreen(
            themeController: theme,
            session: session,
            files: files,
          ),
        ),
      );

      Future<void> tapAndWait(String text) async {
        await tester.ensureVisible(find.text(text));
        await tester.tap(find.text(text));
        await tester.pump();
        await tester.runAsync(() async => session.pending);
        await tester.pumpAndSettle();
      }

      // Export.
      await tapAndWait('Export backup');
      expect(
        files.savedName,
        matches(r'^bracketup-backup-\d{4}-\d\d-\d\d\.json$'),
      );
      expect(find.text('Backup saved.'), findsOneWidget);
      final backup = TournamentBackup.parse(utf8.decode(files.saved!));
      expect(backup.tournaments.map((t) => t.name), [
        'Friday Cup',
        'Chess Night',
      ]);

      // A file that is not a backup changes nothing.
      session.pending = null;
      files.toOpen = Uint8List.fromList(utf8.encode('hello'));
      await tapAndWait('Import backup');
      expect(find.text('This file is not a BracketUp backup.'), findsOneWidget);

      // Both competitions already exist: cancelling the dialog stops the
      // whole import.
      files.toOpen = files.saved;
      await tester.tap(find.text('Import backup'));
      await tester.pumpAndSettle();
      expect(find.text('"Friday Cup" already exists'), findsOneWidget);
      expect(find.text('Apply to the other 1 conflict'), findsOneWidget);
      await tester.tap(find.text('Cancel import'));
      await tester.pumpAndSettle();
      expect(find.text('Import cancelled.'), findsOneWidget);
      expect(session.competitions, hasLength(2));

      // Keep both, applied to every conflict.
      await tester.tap(find.text('Import backup'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply to the other 1 conflict'));
      await tester.pump();
      await tapAndWait('Keep both');
      expect(find.text('"Chess Night" already exists'), findsNothing);
      expect(find.text('Imported 2 competitions'), findsOneWidget);
      expect(session.competitions.map((c) => c.name), [
        'Friday Cup',
        'Chess Night',
        'Friday Cup (imported)',
        'Chess Night (imported)',
      ]);
    },
  );
}
