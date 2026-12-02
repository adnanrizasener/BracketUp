import 'package:bracketup/app/theme/app_theme.dart';
import 'package:bracketup/features/chess/application/chess_controller.dart';
import 'package:bracketup/features/chess/presentation/chess_players_screen.dart';
import 'package:bracketup/features/chess/presentation/chess_round_details_screen.dart';
import 'package:bracketup/features/chess/presentation/chess_settings_screen.dart';
import 'package:bracketup/features/competition/presentation/competition_screen.dart';
import 'package:bracketup/features/competition/presentation/preview_session.dart';
import 'package:bracketup/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> tapText(WidgetTester tester, String label) async {
  final finder = find.text(label).last;
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> addChessPlayer(
  WidgetTester tester,
  String name,
  String elo,
) async {
  await tapText(tester, '+ Add Player');
  final fields = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byType(TextFormField),
  );
  await tester.enterText(fields.first, name);
  await tester.enterText(fields.last, elo);
  await tapText(tester, 'Add');
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pumpAndSettle();
}

Future<void> chooseResult(WidgetTester tester, int index, String label) async {
  final dropdown = find.byType(DropdownButtonFormField<String>).at(index);
  await tester.ensureVisible(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> startApp(WidgetTester tester, PreviewSession session) async {
  await tester.pumpWidget(MyApp(session: session));
  await tapText(tester, 'Continue');
}

Future<void> createClubNight(WidgetTester tester) async {
  await tapText(tester, '+ New Competition');
  await tapText(tester, 'Chess');
  await tapText(tester, 'Next');
  await tester.enterText(find.byType(TextFormField).first, 'Club Night');
  await tapText(tester, 'Next');
  expect(find.text('Swiss'), findsOneWidget);
  await tapText(tester, 'Next');
  expect(find.text('Rounds'), findsWidgets);
  await tapText(tester, 'Elo seeding');
  await tapText(tester, 'Next');
  await addChessPlayer(tester, 'Ada', '2000');
  await addChessPlayer(tester, 'Ben', '1900');
  await addChessPlayer(tester, 'Cem', '1800');
  await addChessPlayer(tester, 'Dua', '');
  expect(find.text('Elo 2000'), findsOneWidget);
  expect(find.text('Unrated'), findsOneWidget);
  await tapText(tester, 'Create');
}

void main() {
  testWidgets('chess tournament: create, pair, score, finish and archive', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = PreviewSession.demo();
    addTearDown(session.dispose);
    await startApp(tester, session);
    await createClubNight(tester);

    // Overview: 4 players, recommended 2 rounds, not started.
    expect(find.text('Club Night'), findsWidgets);
    expect(find.text('0/2'), findsOneWidget);
    expect(find.textContaining('Not started'), findsOneWidget);
    await tapText(tester, 'View Pairings');
    expect(find.text('Chess Pairings'), findsOneWidget);
    expect(find.textContaining('No pairings yet'), findsOneWidget);

    // Elo seeding: Ada (1) - Cem (3), Ben (2) - Dua (unrated, 4).
    await tapText(tester, 'Generate Next Round');
    expect(find.text('Ada vs Cem'), findsOneWidget);
    expect(find.text('Dua vs Ben'), findsOneWidget);
    expect(find.textContaining('Board 1 • White: Ada (2000)'), findsOneWidget);
    expect(find.text('Round 1 of 2'), findsOneWidget);
    // The next round is blocked until every result is entered.
    expect(
      find.textContaining('Enter every result of round 1'),
      findsOneWidget,
    );

    await tapText(tester, 'Round Details');
    expect(find.text('Chess Round Details'), findsOneWidget);
    expect(find.textContaining('Round 1 of 2'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(2));
    await chooseResult(tester, 0, '1–0 • Ada wins');
    // Saving with a missing result asks first.
    await tapText(tester, 'Save Round');
    expect(find.text('Save partial results?'), findsOneWidget);
    await tapText(tester, 'Keep editing');
    await chooseResult(tester, 1, '½–½ • Draw');
    await tapText(tester, 'Save Round');
    expect(find.text('Chess Pairings'), findsOneWidget);
    expect(find.text('1–0'), findsOneWidget);
    expect(find.text('½–½'), findsOneWidget);

    await tapText(tester, 'Standings');
    expect(find.text('Chess Standings'), findsOneWidget);
    expect(find.text('Buchholz'), findsNothing);
    expect(find.text('BH'), findsOneWidget);
    expect(find.text('SB'), findsOneWidget);
    expect(find.text('Ada'), findsOneWidget);
    expect(find.text('1.0'), findsWidgets);
    expect(find.text('0.5'), findsWidgets);

    // Round 2.
    await tapText(tester, 'Matches');
    await tapText(tester, 'Generate Next Round');
    expect(find.text('Round 2 of 2'), findsOneWidget);
    await tapText(tester, 'Round Details');
    for (var i = 0; i < 2; i++) {
      final dropdown = find.byType(DropdownButtonFormField<String>).at(i);
      await tester.ensureVisible(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('½–½').last);
      await tester.pumpAndSettle();
    }
    await tapText(tester, 'Save Round');
    expect(
      find.textContaining('All 2 rounds have been played'),
      findsOneWidget,
    );

    // Finish and archive.
    await tester.tap(find.byTooltip('Competition Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Rounds, pairing and tie-breaks'), findsOneWidget);
    await tapText(tester, 'Finish');
    expect(find.text('Finish Competition'), findsOneWidget);
    expect(find.textContaining('All rounds are complete'), findsOneWidget);
    await tapText(tester, 'Finish');
    expect(find.text('Final Results'), findsOneWidget);
    expect(find.text('CHAMPION'), findsOneWidget);
    expect(find.text('Ada'), findsWidgets);
    expect(find.text('1.5 points'), findsOneWidget);
    expect(find.byTooltip('Competition Settings'), findsNothing);
    await tapText(tester, 'Matches');
    expect(find.text('Generate Next Round'), findsNothing);
    await tapText(tester, 'Round Details');
    expect(find.textContaining('read-only'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('My Competitions'), findsOneWidget);
    expect(find.text('Club Night'), findsNothing);
    await tapText(tester, 'Completed');
    await tapText(tester, 'Club Night');
    expect(find.text('Final Results'), findsOneWidget);
    expect(find.text('CHAMPION'), findsOneWidget);
  });

  testWidgets('invalid Elo is rejected and the wizard blocks bad rounds', (
    tester,
  ) async {
    final session = PreviewSession.demo();
    addTearDown(session.dispose);
    await startApp(tester, session);
    await tapText(tester, '+ New Competition');
    await tapText(tester, 'Chess');
    await tapText(tester, 'Next');
    await tester.enterText(find.byType(TextFormField).first, 'Tiny');
    await tapText(tester, 'Next');
    await tapText(tester, 'Next');
    // Choose 3 rounds: too many for two players (max 1).
    await tester.tap(find.byTooltip('More rounds'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More rounds'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More rounds'));
    await tester.pumpAndSettle();
    expect(find.text('3 rounds'), findsOneWidget);
    await tapText(tester, 'Next');
    await tapText(tester, '+ Add Player');
    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(fields.first, 'Ada');
    await tester.enterText(fields.last, '42');
    await tapText(tester, 'Add');
    expect(
      find.text('Elo must be a whole number from 100 to 3500.'),
      findsOneWidget,
    );
    await tester.enterText(fields.last, '');
    await tapText(tester, 'Add');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await addChessPlayer(tester, 'Ben', '1500');
    expect(find.text('Choose 1-1 rounds for 2 players.'), findsOneWidget);
    final create = find.widgetWithText(FilledButton, 'Create');
    expect(tester.widget<FilledButton>(create).onPressed, isNull);
  });

  testWidgets('demo Swiss tournament shows engine pairings in both themes', (
    tester,
  ) async {
    final session = PreviewSession.demo();
    addTearDown(session.dispose);
    final chess = session.competitions.firstWhere(
      (c) => c.chess && !c.finished,
    );
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: CompetitionScreen(
            key: UniqueKey(),
            session: session,
            competition: chess,
            initialTab: 1,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Round 3 of 5'), findsOneWidget);
      expect(find.textContaining('Board 1'), findsOneWidget);
      expect(find.text('R1'), findsOneWidget);
      // Switching to an earlier round shows its boards.
      await tester.tap(find.text('R1'));
      await tester.pumpAndSettle();
      expect(find.text('Round 1 of 5'), findsOneWidget);
    }
  });

  testWidgets('chess screens fit a small screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = PreviewSession.demo();
    addTearDown(session.dispose);
    final active = session.competitions.firstWhere(
      (c) => c.chess && !c.finished,
    );
    final archived = session.competitions.firstWhere(
      (c) => c.chess && c.finished,
    );
    final chess = ChessController(
      store: session.chessStore!,
      tournamentId: active.id!,
    );
    addTearDown(chess.dispose);
    await tester.runAsync(chess.load);
    final pages = <Widget>[
      ChessRoundDetailsScreen(
        controller: chess,
        roundNumber: 3,
        title: active.name,
      ),
      ChessSettingsScreen(controller: chess),
      ChessPlayerProfileScreen(
        controller: chess,
        playerId: 1,
        tournamentName: active.name,
      ),
      CompetitionScreen(
        session: session,
        competition: archived,
        showFinalResults: true,
      ),
    ];
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      for (final page in pages) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.5),
              ),
              child: KeyedSubtree(key: UniqueKey(), child: page),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '${page.runtimeType}');
      }
    }
    expect(find.text('CHAMPION'), findsOneWidget);
  });
}
