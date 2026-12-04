import 'data/tournament_database.dart';
import 'data/tournament_repository.dart';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/navigation/app_navigation.dart';
import 'app/theme/app_theme.dart';
import 'app/theme/theme_controller.dart';
import 'features/competition/presentation/preview_session.dart';
import 'features/home/home_screen.dart';
import 'features/splash/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SharedPreferences? preferences;
  try {
    preferences = await SharedPreferences.getInstance();
  } on Exception {
    // Without storage the theme still works for this run, defaulting to System.
  }
  final theme = ThemeController(preferences: preferences);
  await theme.load();
  runApp(MyApp(themeController: theme));
}

class MyApp extends StatefulWidget {
  const MyApp({super.key, this.themeController, this.session});
  final ThemeController? themeController;
  final PreviewSession? session;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final ThemeController _theme =
      widget.themeController ?? ThemeController();
  late final PreviewSession _session =
      widget.session ??
      PreviewSession(repository: TournamentRepository(TournamentDatabase()));

  @override
  void initState() {
    super.initState();
    _session.load();
  }

  @override
  void dispose() {
    if (widget.themeController == null) _theme.dispose();
    if (widget.session == null) _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _theme,
    builder: (context, child) => MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'BracketUp',
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: _theme.mode,
      home: Builder(
        builder: (context) => SplashScreen(
          onContinue: () {
            Navigator.of(context).pushReplacement(
              AppNavigation.route<void>(
                HomeScreen(session: _session, themeController: _theme),
                name: '/home',
              ),
            );
          },
        ),
      ),
    ),
  );
}
