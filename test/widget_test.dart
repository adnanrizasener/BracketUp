import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bracketup/app/navigation/app_navigation.dart';
import 'package:bracketup/app/theme/app_theme.dart';
import 'package:bracketup/app/theme/theme_controller.dart';
import 'package:bracketup/features/competition/presentation/competition_screen.dart';
import 'package:bracketup/features/competition/presentation/preview_session.dart';
import 'package:bracketup/features/matches/match_screens.dart';
import 'package:bracketup/main.dart';
import 'package:bracketup/data/tournament_database.dart';
import 'package:bracketup/data/tournament_repository.dart';

Future<void> tapText(WidgetTester tester, String label) async {
  final finder = find.text(label).last;
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> startHome(
  WidgetTester tester, {
  PreviewSession? session,
  ThemeController? theme,
}) async {
  await tester.pumpWidget(
    MyApp(session: session ?? PreviewSession.demo(), themeController: theme),
  );
  expect(find.text('Track matches with friends.'), findsOneWidget);
  await tapText(tester, 'Continue');
}

Future<void> addPlayer(WidgetTester tester, String name) async {
  await tapText(tester, '+ Add Player');
  await tester.enterText(find.byType(TextFormField).last, name);
  await tapText(tester, 'Add');
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pumpAndSettle();
}

class RecordingRepository extends TournamentRepository {
  RecordingRepository() : super(TournamentDatabase());
  bool fail = true;
  final List<CompetitionPreview> saved = [];
  @override
  Future<List<CompetitionPreview>> readAll() async => saved;
  @override
  Future<void> create(CompetitionPreview tournament) async {
    if (fail) {
      throw const TournamentStorageException('create', 'disk unavailable');
    }
    tournament.id = 42;
    saved.add(tournament);
  }
}

void main() {
  testWidgets(
    'Creation retries failed storage and returns to saved home entry',
    (tester) async {
      final repository = RecordingRepository();
      final session = PreviewSession(repository: repository);
      addTearDown(session.dispose);
      await startHome(tester, session: session);
      expect(find.text('PS Cafe League'), findsNothing);
      await tapText(tester, '+ New Competition');
      await tapText(tester, 'Football');
      await tapText(tester, 'Next');
      await tester.enterText(find.byType(TextFormField).first, 'Saved Cup');
      await tapText(tester, 'Next');
      await tapText(tester, 'Next');
      await tapText(tester, 'Next');
      await addPlayer(tester, 'Ada');
      await addPlayer(tester, 'Ece');
      await tapText(tester, 'Create');
      expect(
        find.text('Could not save competition. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Players & Review'), findsOneWidget);
      expect(session.competitions, isEmpty);
      repository.fail = false;
      await tapText(tester, 'Create');
      expect(find.text('Saved Cup'), findsOneWidget);
      expect(repository.saved.single.id, 42);
      expect(repository.saved.single.players, ['Ada', 'Ece']);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('My Competitions'), findsOneWidget);
      expect(find.text('Saved Cup'), findsOneWidget);
    },
  );

  testWidgets(
    'Splash opens reference Home and all navigation is button driven',
    (tester) async {
      await startHome(tester);
      expect(find.text('My Competitions'), findsOneWidget);
      expect(find.text('PS Cafe League'), findsOneWidget);
      expect(find.text('Friday Billiards'), findsOneWidget);
      expect(find.text('Chess S1'), findsOneWidget);
      expect(find.text('+ New Competition'), findsOneWidget);
      await tester.drag(find.text('PS Cafe League'), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(find.text('My Competitions'), findsOneWidget);
      expect(find.byType(PageView), findsNothing);

      await tapText(tester, 'Completed');
      expect(find.text('Archive'), findsOneWidget);
      await tapText(tester, 'NBA Blacktop S1');
      expect(find.text('Final Results'), findsOneWidget);
      expect(find.text('+ Add Match'), findsNothing);
      await tapText(tester, 'Matches');
      await tester.tap(find.textContaining('Ahmet vs Mehmet').first);
      await tester.pumpAndSettle();
      expect(find.text('Edit Result'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('NBA Blacktop S1'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Archive'), findsOneWidget);
    },
  );

  testWidgets('Light Dark System update appearance without losing navigation', (
    tester,
  ) async {
    final theme = ThemeController();
    addTearDown(theme.dispose);
    final dispatcher = tester.binding.platformDispatcher;
    addTearDown(dispatcher.clearPlatformBrightnessTestValue);
    dispatcher.platformBrightnessTestValue = Brightness.light;
    await startHome(tester, theme: theme);
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.system);
    expect(app.theme!.useMaterial3, isTrue);
    expect(app.darkTheme!.useMaterial3, isTrue);
    await tester.tap(find.byTooltip('App Settings'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Dark mode');
    expect(theme.mode, ThemeMode.dark);
    expect(
      Theme.of(tester.element(find.text('App Settings'))).brightness,
      Brightness.dark,
    );
    await tapText(tester, 'Light mode');
    expect(
      Theme.of(tester.element(find.text('App Settings'))).brightness,
      Brightness.light,
    );
    await tapText(tester, 'System theme');
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('App Settings'))).brightness,
      Brightness.dark,
    );
    expect(find.text('App Settings'), findsOneWidget);
  });

  test(
    'Theme preference reloads and invalid or missing values use System',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final theme = ThemeController(preferences: preferences);
      final reloaded = ThemeController(preferences: preferences);
      addTearDown(theme.dispose);
      addTearDown(reloaded.dispose);
      await theme.load();
      expect(theme.mode, ThemeMode.system);
      await theme.select(ThemeMode.dark);
      expect(preferences.getString(ThemeController.preferenceKey), 'dark');
      await reloaded.load();
      expect(reloaded.mode, ThemeMode.dark);
      await preferences.setString(ThemeController.preferenceKey, 'invalid');
      await reloaded.load();
      expect(reloaded.mode, ThemeMode.system);
    },
  );

  test('Theme preference survives a fresh preferences instance', () async {
    SharedPreferences.setMockInitialValues({
      ThemeController.preferenceKey: 'light',
    });
    final theme = ThemeController(
      preferences: await SharedPreferences.getInstance(),
    );
    addTearDown(theme.dispose);
    await theme.load();
    expect(theme.mode, ThemeMode.light);
  });

  testWidgets('Wizard preserves values and confirms Android exit', (
    tester,
  ) async {
    await startHome(tester);
    await tapText(tester, '+ New Competition');
    final next = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Next'),
    );
    expect(next.onPressed, isNull);
    await tapText(tester, 'Football');
    await tapText(tester, 'Next');
    await tapText(tester, 'Next');
    expect(find.text('Enter a competition name'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Campus Cup');
    await tapText(tester, 'Next');
    expect(find.text('Format & Rules'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Campus Cup'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tapText(tester, 'Keep editing');
    expect(find.text('Select Game'), findsOneWidget);
    await tapText(tester, 'Back');
    await tapText(tester, 'Discard');
    expect(find.text('My Competitions'), findsOneWidget);
  });

  testWidgets(
    'Custom wizard creates Free Play with optional Stats and winner-only results',
    (tester) async {
      final session = PreviewSession.demo();
      addTearDown(session.dispose);
      await startHome(tester, session: session);
      await tapText(tester, '+ New Competition');
      await tapText(tester, 'Custom Game');
      await tapText(tester, 'Next');
      await tester.enterText(
        find.byType(TextFormField).first,
        'Campus Billiards',
      );
      await tapText(tester, 'Next');
      expect(find.text('Free Play'), findsOneWidget);
      expect(find.text('League'), findsOneWidget);
      expect(find.text('Knockout'), findsOneWidget);
      await tapText(tester, 'Next');
      await tapText(tester, 'Winner only');
      await tapText(tester, 'Next');
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Create'))
            .onPressed,
        isNull,
      );
      await addPlayer(tester, 'Ada');
      await addPlayer(tester, 'Ada');
      expect(find.text('Player already added'), findsOneWidget);
      await tapText(tester, 'Cancel');
      await addPlayer(tester, 'Ece');
      await tapText(tester, 'Create');
      expect(find.text('Campus Billiards'), findsOneWidget);
      expect(find.text('Stats'), findsOneWidget);
      expect(find.text('Min. games'), findsNothing);
      await tapText(tester, '+ Add Match');
      await tapText(tester, 'Next');
      expect(find.text('Who won?'), findsOneWidget);
      await tapText(tester, 'Ada');
      await tapText(tester, 'Save Match');
      expect(find.text('Campus Billiards'), findsOneWidget);
      expect(session.competitions.last.matches.single.result, 'Winner: Ada');
    },
  );

  testWidgets(
    'Football match saves and returns to dashboard; editing updates history',
    (tester) async {
      final session = PreviewSession.demo();
      addTearDown(session.dispose);
      await startHome(tester, session: session);
      await tapText(tester, 'PS Cafe League');
      await tapText(tester, '+ Add Match');
      await tapText(tester, 'Next');
      await tester.enterText(find.byType(TextFormField).at(0), '6');
      await tester.enterText(find.byType(TextFormField).at(1), '4');
      await tapText(tester, 'Save Match');
      expect(find.text('PS Cafe League'), findsOneWidget);
      expect(session.competitions.first.matches.first.result, '6–4');
      await tapText(tester, 'Matches');
      await tester.tap(find.textContaining('Ahmet + Mehmet vs Veli').first);
      await tester.pumpAndSettle();
      await tapText(tester, 'Edit Result');
      await tester.enterText(find.byType(TextFormField).at(0), '7');
      await tapText(tester, 'Save Match');
      expect(session.competitions.first.matches.first.result, '7–4');
      expect(find.text('PS Cafe League'), findsOneWidget);
    },
  );

  testWidgets(
    'Player profile, standings and competition finish are reachable',
    (tester) async {
      final session = PreviewSession.demo();
      addTearDown(session.dispose);
      await startHome(tester, session: session);
      await tapText(tester, 'PS Cafe League');
      await tapText(tester, 'Standings');
      expect(find.text('Not Eligible • Fewer than 10 matches'), findsOneWidget);
      await tapText(tester, 'Players');
      await tapText(tester, 'Mehmet');
      expect(find.text('Player Profile'), findsOneWidget);
      await tapText(tester, 'Back');
      await tester.tap(find.byTooltip('Competition Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Competition Settings'), findsOneWidget);
      await tapText(tester, 'Finish');
      expect(find.text('Finish Competition'), findsOneWidget);
      await tapText(tester, 'Finish');
      expect(find.text('Final Results'), findsOneWidget);
      expect(find.text('CHAMPION'), findsOneWidget);
      expect(session.competitions.first.finished, isTrue);
      expect(find.byTooltip('Competition Settings'), findsNothing);
      await tapText(tester, 'Overview');
      expect(find.text('+ Add Match'), findsNothing);
    },
  );

  testWidgets(
    'Chess presentation exposes pairings, round details and standings',
    (tester) async {
      await startHome(tester);
      await tapText(tester, 'Chess S1');
      await tapText(tester, 'View Pairings');
      expect(find.text('Chess Pairings'), findsOneWidget);
      await tapText(tester, 'Round Details');
      expect(find.text('Chess Round Details'), findsOneWidget);
      expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(3));
      await tapText(tester, 'Save Round');
      await tapText(tester, 'Standings');
      expect(find.text('Chess Standings'), findsOneWidget);
      expect(find.textContaining('Buchholz'), findsOneWidget);
    },
  );

  testWidgets('Basketball rejects draws and match edits confirm discard', (
    tester,
  ) async {
    final session = PreviewSession.demo();
    final competition = CompetitionPreview(
      name: 'Blacktop',
      game: 'Basketball',
      format: 'Season Tracker',
      players: ['Ada', 'Ece'],
    );
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => AppNavigation.open(
                context,
                MatchResultScreen(
                  competition: competition,
                  session: session,
                  home: 'Ada',
                  away: 'Ece',
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tapText(tester, 'Open');
    await tester.enterText(find.byType(TextFormField).at(0), '80');
    await tester.enterText(find.byType(TextFormField).at(1), '80');
    await tapText(tester, 'Save Match');
    expect(competition.matches, isEmpty);
    expect(find.text('Basketball cannot end in a draw.'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tapText(tester, 'Keep editing');
    await tester.enterText(find.byType(TextFormField).at(1), '79');
    await tapText(tester, 'Save Match');
    expect(competition.matches.single.result, '80–79');
  });

  testWidgets(
    'Small screen and large text render every competition view in both themes',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final session = PreviewSession.demo();
      addTearDown(session.dispose);
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        for (final competition in session.competitions) {
          for (var tab = 0; tab < 4; tab++) {
            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                home: MediaQuery(
                  data: const MediaQueryData(
                    size: Size(320, 640),
                    textScaler: TextScaler.linear(1.5),
                  ),
                  child: CompetitionScreen(
                    key: UniqueKey(),
                    session: session,
                    competition: competition,
                    initialTab: tab,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '${competition.name} tab $tab ${theme.brightness}',
            );
          }
        }
      }
    },
  );

  if (const bool.fromEnvironment('RENDER_PREVIEWS')) {
    testWidgets('Export reference comparison previews', (tester) async {
      final fontFile = File(
        '${File(Platform.resolvedExecutable).parent.parent.parent.path}/material_fonts/roboto-regular.ttf',
      );
      if (fontFile.existsSync()) {
        final loader = FontLoader('Roboto')
          ..addFont(
            Future.value(ByteData.sublistView(fontFile.readAsBytesSync())),
          );
        await loader.load();
      }
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final theme = ThemeController();
      addTearDown(theme.dispose);
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MyApp(themeController: theme, session: PreviewSession.demo()),
        ),
      );
      Future<void> capture(String name) async {
        await tester.pumpAndSettle();
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final result = await render.toImage(pixelRatio: 1);
        final bytes = await result.toByteData(format: ui.ImageByteFormat.png);
        await tester.runAsync(() async {
          final folder = Directory(
            '${Directory.systemTemp.path}/bracketup-previews',
          );
          await folder.create(recursive: true);
          await File('${folder.path}/$name.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
        });
        result.dispose();
      }

      await capture('splash');
      await tapText(tester, 'Continue');
      await capture('home-light');
      await theme.select(ThemeMode.dark);
      await capture('home-dark');
      await tapText(tester, 'PS Cafe League');
      await capture('dashboard-dark');
      await tapText(tester, 'Standings');
      await capture('standings-dark');
      await theme.select(ThemeMode.light);
      await capture('standings-light');
    });
  }
}
