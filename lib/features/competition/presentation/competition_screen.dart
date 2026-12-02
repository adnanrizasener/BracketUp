import 'package:flutter/material.dart';

import '../../../data/standings.dart';
import '../../../app/navigation/app_navigation.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../../../shared/widgets/competition_widgets.dart';
import '../../matches/match_screens.dart';
import '../../players/player_screens.dart';
import 'competition_settings_screen.dart';
import 'preview_session.dart';
import 'standings_screen.dart';
import '../../chess/application/chess_controller.dart';
import '../../chess/presentation/chess_overview_screen.dart';
import '../../chess/presentation/chess_pairings_screen.dart';
import '../../chess/presentation/chess_players_screen.dart';
import '../../chess/presentation/chess_standings_screen.dart';

class CompetitionScreen extends StatefulWidget {
  const CompetitionScreen({
    super.key,
    required this.session,
    required this.competition,
    this.initialTab = 0,
    this.showFinalResults = false,
  });
  final PreviewSession session;
  final CompetitionPreview competition;
  final int initialTab;
  final bool showFinalResults;
  @override
  State<CompetitionScreen> createState() => _CompetitionScreenState();
}

class _CompetitionScreenState extends State<CompetitionScreen> {
  late int _tab = widget.initialTab;
  int _previousTab = 0;
  late bool _finalResults = widget.showFinalResults;
  CompetitionPreview get competition => widget.competition;

  /// Chess tournaments are driven by the chess application service.
  ChessController? _chess;

  @override
  void initState() {
    super.initState();
    final store = widget.session.chessStore;
    if (competition.chess && store != null && competition.id != null) {
      _chess = ChessController(store: store, tournamentId: competition.id!)
        ..load();
    }
  }

  @override
  void dispose() {
    _chess?.dispose();
    super.dispose();
  }

  Widget _chessUnavailable() =>
      const InfoPanel('Chess data is unavailable for this competition.');

  void _select(int value) {
    if (value == _tab && !_finalResults) return;
    setState(() {
      _previousTab = _tab;
      _tab = value;
      _finalResults = false;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.session, ?_chess]),
    builder: (context, child) {
      final labels = [
        'Overview',
        'Matches',
        competition.freePlay ? 'Stats' : 'Standings',
        'Players',
      ];
      final title = _finalResults
          ? 'Final Results'
          : switch (_tab) {
              0 => competition.name,
              1 => competition.chess ? 'Chess Pairings' : 'Match History',
              2 => competition.chess ? 'Chess Standings' : labels[2],
              _ => 'Players',
            };
      final chess = _chess;
      final content = competition.chess
          ? (chess == null
                ? _chessUnavailable()
                : _finalResults
                ? ChessFinalResultsContent(
                    controller: chess,
                    competition: competition,
                  )
                : switch (_tab) {
                    0 => ChessOverviewContent(
                      controller: chess,
                      title: competition.name,
                      onPairings: () => _select(1),
                      onStandings: () => _select(2),
                      onFinalResults: () =>
                          setState(() => _finalResults = true),
                    ),
                    1 => ChessPairingsContent(
                      controller: chess,
                      title: competition.name,
                    ),
                    2 => ChessStandingsContent(controller: chess),
                    _ => ChessPlayersContent(
                      controller: chess,
                      competition: competition,
                      session: widget.session,
                    ),
                  })
          : _finalResults
          ? FinalResultsContent(competition: competition)
          : switch (_tab) {
              0 => _overview(),
              1 => MatchHistoryContent(
                competition: competition,
                session: widget.session,
                onSaved: () => _select(0),
              ),
              2 => StandingsContent(competition: competition),
              _ => PlayersContent(
                competition: competition,
                session: widget.session,
              ),
            };
      return PopScope(
        canPop: _tab == 0 && !_finalResults,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _select(0);
        },
        child: AppScaffold(
          title: title,
          subtitle:
              '${competition.summary}${competition.finished ? ' • Completed' : ''}',
          actions: [
            if (!competition.finished)
              IconButton(
                tooltip: 'Competition Settings',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () async {
                  await AppNavigation.open(
                    context,
                    CompetitionSettingsScreen(
                      competition: competition,
                      session: widget.session,
                      chess: _chess,
                    ),
                  );
                  if (mounted && competition.finished) {
                    await _chess?.load();
                    if (mounted) setState(() => _finalResults = true);
                  }
                },
              ),
          ],
          footer: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: _select,
            height: 72,
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.home_outlined),
                label: 'Overview',
              ),
              const NavigationDestination(
                icon: Icon(Icons.list_alt),
                label: 'Matches',
              ),
              NavigationDestination(
                icon: const Icon(Icons.bar_chart),
                label: labels[2],
                enabled: !competition.freePlay || competition.showStats,
              ),
              const NavigationDestination(
                icon: Icon(Icons.people_outline),
                label: 'Players',
              ),
            ],
          ),
          children: [
            ClipRect(
              child: AnimatedSwitcher(
                duration: AppNavigation.duration,
                layoutBuilder: (current, previous) =>
                    current ?? const SizedBox.shrink(),
                transitionBuilder: (child, animation) => SlideTransition(
                  position:
                      Tween(
                        begin: Offset(_tab >= _previousTab ? 1 : -1, 0),
                        end: Offset.zero,
                      ).animate(
                        CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeInOut,
                        ),
                      ),
                  child: child,
                ),
                child: KeyedSubtree(
                  key: ValueKey('$_tab-$_finalResults'),
                  child: content,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _overview() {
    final eligible = calculateStandings(competition)
        .where((row) => row.seasonEligible)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatCards({
          'Players': '${competition.players.length}',
          'Matches': competition.referenceData
              ? (competition.freePlay
                    ? '18'
                    : competition.chess
                    ? '3 rounds'
                    : '42')
              : '${competition.matches.length}',
          if (competition.season) 'Min. games': '10',
        }),
        const SizedBox(height: 16),
        if (competition.season &&
            (competition.referenceData || eligible.isNotEmpty)) ...[
          ChoiceCard(
            title:
                'Leader: ${competition.referenceData ? 'Mehmet' : eligible.first.player.name}',
            subtitle:
                '${competition.referenceData ? '2.33' : eligible.first.ppm.toStringAsFixed(2)} PPM \u2022 Eligible',
          ),
          const SizedBox(height: 16),
        ],
        if (competition.finished)
          AppButton(
            label: 'View Final Results',
            onPressed: () => setState(() => _finalResults = true),
          )
        else
          AppButton(
            label: competition.chess
                ? 'View Pairings'
                : competition.matches.any((m) => m.fixture)
                ? 'View Fixtures'
                : '+ Add Match',
            onPressed: () async {
              if (competition.chess ||
                  competition.matches.any((m) => m.fixture)) {
                _select(1);
                return;
              }
              final saved = await AppNavigation.open<bool>(
                context,
                MatchSetupScreen(
                  competition: competition,
                  session: widget.session,
                ),
              );
              if (saved == true && mounted) _select(0);
            },
          ),
        const SizedBox(height: 20),
        const SectionTitle('Recent matches'),
        const SizedBox(height: 8),
        if (competition.matches.isEmpty)
          InfoPanel(
            competition.chess
                ? 'Open pairings to view the current round.'
                : 'No matches yet. Add your first match.',
          ),
        for (final match in competition.matches.take(3))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: MatchCard(match: match, onTap: () => _select(1)),
          ),
        if (competition.freePlay)
          const InfoPanel('No fixtures, minimum matches or required champion.'),
        if (competition.format == 'Knockout')
          const InfoPanel(
            'Elimination bracket • Winners advance to the final.',
          ),
        if (competition.format == 'League' ||
            competition.format == 'Round Robin')
          const InfoPanel('Round Robin • Matches and standings'),
      ],
    );
  }
}
