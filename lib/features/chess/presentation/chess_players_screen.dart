import 'package:flutter/material.dart';

import '../../../app/navigation/app_navigation.dart';
import '../../../data/chess_integration.dart';
import '../../../data/tournament_repository.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../../competition/presentation/preview_session.dart';
import '../application/chess_controller.dart';
import '../domain/chess_color_service.dart';
import '../domain/chess_standings_service.dart';
import 'chess_settings_screen.dart';
import 'chess_standings_screen.dart';

/// Players tab of a chess tournament: roster, Elo and per-player results.
class ChessPlayersContent extends StatelessWidget {
  const ChessPlayersContent({
    super.key,
    required this.controller,
    required this.competition,
    required this.session,
  });
  final ChessController controller;
  final CompetitionPreview competition;
  final PreviewSession session;

  bool get _rosterLocked =>
      controller.finished || controller.generatedRounds > 0;

  Future<void> _add(BuildContext context) async {
    final entry = await askChessPlayer(context, competition.players);
    if (entry == null) return;
    try {
      await session.addPlayer(competition, entry.$1, elo: entry.$2);
      await controller.load();
    } catch (error) {
      if (context.mounted) {
        final cause = error is TournamentStorageException ? error.cause : error;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              cause is StateError
                  ? cause.message
                  : cause is ChessStoreException
                  ? cause.message
                  : 'Could not add player. Please try again.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, child) {
      if (!controller.ready) {
        return controller.loadError == null
            ? const Center(child: CircularProgressIndicator())
            : InfoPanel(controller.loadError!);
      }
      final players = controller.state!.players;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${players.length} participants'),
          const SizedBox(height: 16),
          for (final player in players)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ChoiceCard(
                title: player.name,
                subtitle:
                    '${player.elo == null ? 'Unrated' : 'Elo ${player.elo}'} • '
                    '${formatChessPoints(controller.standingOf(player.id)?.points ?? 0)} pts',
                onTap: () => AppNavigation.open<void>(
                  context,
                  ChessPlayerProfileScreen(
                    controller: controller,
                    playerId: player.id,
                    tournamentName: competition.name,
                  ),
                ),
              ),
            ),
          if (!controller.finished)
            AppButton(
              label: '+ Add Player',
              outlined: true,
              onPressed:
                  _rosterLocked || players.length >= ChessSettings.maxPlayers
                  ? null
                  : () => _add(context),
            ),
          if (!controller.finished && _rosterLocked)
            const InfoPanel(
              'The roster and Elo ratings are locked after round 1 is generated.',
            ),
        ],
      );
    },
  );
}

class ChessPlayerProfileScreen extends StatelessWidget {
  const ChessPlayerProfileScreen({
    super.key,
    required this.controller,
    required this.playerId,
    required this.tournamentName,
  });
  final ChessController controller;
  final int playerId;
  final String tournamentName;

  Future<void> _editElo(BuildContext context, ChessPlayer player) async {
    final entry = await askChessPlayer(
      context,
      const [],
      title: 'Edit Elo',
      initialName: player.name,
      initialElo: player.elo,
      editName: false,
    );
    if (entry == null) return;
    final error = await controller.setElo(player.id, entry.$2);
    if (error != null && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, child) {
      final player = controller.player(playerId);
      final row = controller.standingOf(playerId);
      final state = controller.state;
      if (player == null || row == null || state == null) {
        return AppScaffold(
          title: 'Player Profile',
          children: const [InfoPanel('This player is no longer available.')],
        );
      }
      final colors = ChessColorService.histories([
        playerId,
      ], state.rounds)[playerId]!;
      return AppScaffold(
        title: 'Player Profile',
        subtitle: tournamentName,
        footer: AppButton(
          label: 'Back',
          outlined: true,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              player.name,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ),
          StatCards({
            'Wins': '${row.wins}',
            'Draws': '${row.draws}',
            'Losses': '${row.losses}',
            'Byes': '${row.byes}',
          }),
          ChoiceCard(
            title: '${formatChessPoints(row.points)} points • Rank ${row.rank}',
            subtitle:
                'Buchholz ${formatChessPoints(row.buchholz)} • Sonneborn-Berger ${formatChessPoints(row.sonnebornBerger)}',
          ),
          ChoiceCard(
            title: player.elo == null ? 'Unrated' : 'Elo ${player.elo}',
            subtitle: controller.generatedRounds == 0 && !controller.finished
                ? 'Tap to edit (seeding only)'
                : 'Used for seeding only • Locked',
            onTap: controller.generatedRounds == 0 && !controller.finished
                ? () => _editElo(context, player)
                : null,
          ),
          ChoiceCard(
            title: 'Colours: ${colors.whites} white • ${colors.blacks} black',
            subtitle: colors.colors.isEmpty
                ? 'No games played yet'
                : colors.colors
                      .map((c) => c == ChessColor.white ? 'W' : 'B')
                      .join(' '),
          ),
          const SectionTitle('Games'),
          for (final round in state.rounds)
            for (final board in round.boards.where(
              (b) => b.playerIds.contains(playerId),
            ))
              ChoiceCard(
                title: board.isBye
                    ? 'Round ${round.number} • Bye'
                    : 'Round ${round.number} • vs ${controller.playerName(board.whitePlayerId == playerId ? board.blackPlayerId! : board.whitePlayerId)}',
                subtitle: board.isBye
                    ? '+1 point'
                    : '${board.whitePlayerId == playerId ? 'White' : 'Black'} • Board ${board.board}',
                trailing: Text(
                  board.outcome?.label ?? '—',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          if (state.rounds.isEmpty) const InfoPanel('No rounds generated yet.'),
        ],
      );
    },
  );
}

/// Final Results for a completed chess tournament.
class ChessFinalResultsContent extends StatelessWidget {
  const ChessFinalResultsContent({
    super.key,
    required this.controller,
    required this.competition,
  });
  final ChessController controller;
  final CompetitionPreview competition;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, child) {
      if (!controller.ready) {
        return controller.loadError == null
            ? const Center(child: CircularProgressIndicator())
            : InfoPanel(controller.loadError!);
      }
      final state = controller.state!;
      final played =
          controller.completedGames > 0 ||
          state.rounds.any((round) => round.bye != null);
      final winner = played ? controller.standings.firstOrNull : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (winner != null)
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                children: [
                  Text(
                    'CHAMPION',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    winner.player.name,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text('${formatChessPoints(winner.points)} points'),
                ],
              ),
            )
          else
            InfoPanel(
              controller.finished
                  ? 'Competition completed. No games were played, so there is no champion.'
                  : 'Final results are available after the tournament is finished.',
            ),
          const SizedBox(height: 20),
          ChoiceCard(title: competition.name, subtitle: competition.summary),
          const SizedBox(height: 12),
          InfoPanel(
            '${state.rounds.length} of ${state.settings.rounds} rounds • ${controller.completedGames} games • ${state.players.length} players',
          ),
          const SizedBox(height: 12),
          const SectionTitle('Final standings'),
          const SizedBox(height: 12),
          ChessStandingsTable(rows: controller.standings),
        ],
      );
    },
  );
}
