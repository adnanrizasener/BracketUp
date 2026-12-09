import 'package:bracketup/app/theme/app_theme.dart';
import 'package:bracketup/data/chess_integration.dart';
import 'package:bracketup/data/tournament.dart';
import 'package:bracketup/features/chess/domain/chess_standings_service.dart';
import 'package:bracketup/features/chess/presentation/chess_standings_screen.dart';
import 'package:bracketup/features/competition/presentation/standings_screen.dart';
import 'package:bracketup/shared/widgets/app_scaffold.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> pumpAt(WidgetTester tester, double width, Widget child) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: child));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Widget page(Widget body) => AppScaffold(
  title: 'Cup',
  actions: [
    IconButton(
      tooltip: 'Settings',
      icon: const Icon(Icons.settings_outlined),
      onPressed: () {},
    ),
  ],
  children: [body],
);

CompetitionPreview league({String format = 'League', bool winnerOnly = false}) {
  final competition = CompetitionPreview(
    name: 'Cup',
    game: 'Football',
    format: format,
    winnerOnly: winnerOnly,
    winPoints: '3',
    drawPoints: '1',
    lossPoints: '0',
    playerRecords: const [
      TournamentPlayer(id: 1, tournamentId: 1, name: 'Ada'),
      TournamentPlayer(id: 2, tournamentId: 1, name: 'Ece'),
    ],
  );
  competition.matches.add(
    MatchPreview(
      home: '',
      away: '',
      homePlayerIds: const [1],
      awayPlayerIds: const [2],
      homeScore: winnerOnly ? null : 4,
      awayScore: winnerOnly ? null : 1,
      winnerSide: winnerOnly ? 0 : null,
      status: 'completed',
    ),
  );
  return competition;
}

AppTable table(WidgetTester tester) =>
    tester.widget<AppTable>(find.byType(AppTable));

void main() {
  testWidgets('wide window centres content, app bar and footer at 720px', (
    tester,
  ) async {
    await pumpAt(
      tester,
      1440,
      AppScaffold(
        title: 'Cup',
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {},
          ),
        ],
        footer: const Text('Footer'),
        children: const [SizedBox(key: Key('body'), height: 40)],
      ),
    );
    final body = tester.getRect(find.byKey(const Key('body')));
    // 720px column with the usual 24px gutters.
    expect(body.width, 672);
    expect(body.left, (1440 - 720) / 2 + 24);
    final back = tester.getRect(find.byType(BackButton));
    final action = tester.getRect(find.byTooltip('Settings'));
    expect(back.left, greaterThanOrEqualTo((1440 - 720) / 2));
    expect(action.right, lessThanOrEqualTo((1440 + 720) / 2));
    final footer = tester.getRect(find.text('Footer'));
    expect(footer.left, greaterThanOrEqualTo((1440 - 720) / 2));
    // The scroll view still spans the window, so the margins scroll too.
    expect(tester.getRect(find.byType(ListView)).width, 1440);
  });

  testWidgets('phone keeps full-width content and the standard app bar', (
    tester,
  ) async {
    await pumpAt(
      tester,
      412,
      const AppScaffold(
        title: 'Cup',
        children: [SizedBox(key: Key('body'), height: 40)],
      ),
    );
    expect(tester.getRect(find.byKey(const Key('body'))).width, 412 - 48);
    final bar = tester.widget<AppBar>(find.byType(AppBar));
    expect(bar.leading, isA<BackButton>());
    expect(tester.getRect(find.byType(BackButton)).left, lessThan(16));
  });

  group('league standings', () {
    testWidgets('phone shows the compact columns', (tester) async {
      await pumpAt(tester, 412, page(StandingsContent(competition: league())));
      expect(table(tester).headers, ['# Player', 'P', 'W', 'D', 'Pts']);
      expect(table(tester).rows.first, ['1 Ada', '1', '1', '0', '3']);
    });

    testWidgets('wide window adds losses and score columns', (tester) async {
      await pumpAt(tester, 1280, page(StandingsContent(competition: league())));
      expect(table(tester).headers, [
        '# Player',
        'P',
        'W',
        'D',
        'L',
        'For',
        'Agst',
        '+/-',
        'Pts',
      ]);
      expect(table(tester).rows, [
        ['1 Ada', '1', '1', '0', '0', '4', '1', '+3', '3'],
        ['2 Ece', '1', '0', '0', '1', '1', '4', '-3', '0'],
      ]);
    });

    testWidgets('wide Season Tracker shows Pts and PPM', (tester) async {
      final season = league(format: 'Season Tracker');
      // Season ranking needs 10 matches; use a fully eligible pair.
      for (var i = 0; i < 9; i++) {
        season.matches.add(season.matches.first);
      }
      await pumpAt(tester, 1280, page(StandingsContent(competition: season)));
      expect(table(tester).headers.sublist(8), ['Pts', 'PPM']);
      expect(table(tester).rows.first.sublist(8), ['30', '3.00']);
    });

    testWidgets('wide winner-only results hide draws and scores', (
      tester,
    ) async {
      await pumpAt(
        tester,
        1280,
        page(
          StandingsContent(
            competition: league(format: 'Free Play', winnerOnly: true),
          ),
        ),
      );
      expect(table(tester).headers, ['# Player', 'P', 'W', 'L', 'Win %']);
    });
  });

  group('chess standings', () {
    final ada = ChessStanding(const ChessPlayer(id: 1, name: 'Ada', elo: 1800))
      ..rank = 1
      ..startingRank = 2
      ..pointsHalf = 3
      ..wins = 1
      ..byes = 1
      ..buchholzHalf = 2
      ..sonnebornBergerQuarter = 4;

    testWidgets('phone keeps the nine columns', (tester) async {
      await pumpAt(tester, 412, page(ChessStandingsTable(rows: [ada])));
      expect(table(tester).headers, [
        '#',
        'Player',
        'Pts',
        'Elo',
        'W',
        'D',
        'L',
        'BH',
        'SB',
      ]);
    });

    testWidgets('wide window adds games, byes and starting rank', (
      tester,
    ) async {
      await pumpAt(tester, 1280, page(ChessStandingsTable(rows: [ada])));
      expect(table(tester).headers, [
        '#',
        'Player',
        'Pts',
        'Elo',
        'G',
        'W',
        'D',
        'L',
        'Bye',
        'BH',
        'SB',
        'Start',
      ]);
      expect(table(tester).rows.single, [
        '1',
        'Ada',
        '1.5',
        '1800',
        '1',
        '1',
        '0',
        '0',
        '1',
        '1.0',
        '1.0',
        '2',
      ]);
    });
  });
}
