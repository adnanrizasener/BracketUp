import 'package:flutter/material.dart';

import '../../../data/chess_integration.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../application/chess_controller.dart';
import '../domain/chess_standings_service.dart';
import 'chess_round_details_screen.dart';

/// Overview tab of a chess tournament (dashboard).
class ChessOverviewContent extends StatelessWidget {
  const ChessOverviewContent({
    super.key,
    required this.controller,
    required this.title,
    required this.onPairings,
    required this.onStandings,
    this.onFinalResults,
  });
  final ChessController controller;
  final String title;
  final VoidCallback onPairings;
  final VoidCallback onStandings;
  final VoidCallback? onFinalResults;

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
      final round = controller.currentRound;
      final total = controller.totalRounds;
      final completeRounds = state.rounds.where((r) => r.complete).length;
      final leader =
          controller.completedGames == 0 &&
              !state.rounds.any((r) => r.bye != null)
          ? null
          : controller.standings.firstOrNull;
      final status = controller.finished
          ? 'Completed • ${state.rounds.length} of $total rounds played'
          : round == null
          ? 'Not started • Generate round 1 from Pairings'
          : !round.complete
          ? 'Round ${round.number} in progress • ${round.pendingGames} result(s) pending'
          : controller.generatedRounds >= total
          ? 'All rounds played • Finish the tournament in Settings'
          : 'Round ${round.number} complete • Ready for round ${round.number + 1}';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StatCards({
            'Players': '${state.players.length}',
            'Round': '${round?.number ?? 0}/$total',
            'Pending': '${controller.pendingGames}',
          }),
          const SizedBox(height: 16),
          ChoiceCard(title: 'Status', subtitle: status),
          const SizedBox(height: 12),
          Semantics(
            label: 'Tournament progress',
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : completeRounds / total,
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$completeRounds of $total rounds complete • ${controller.completedGames} games played • ${controller.pendingGames} pending',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          if (leader != null) ...[
            ChoiceCard(
              title:
                  '${controller.finished ? 'Winner' : 'Leader'}: ${leader.player.name}',
              subtitle:
                  '${formatChessPoints(leader.points)} points • ${leader.wins}W ${leader.draws}D ${leader.losses}L',
              onTap: onStandings,
            ),
            const SizedBox(height: 16),
          ],
          if (controller.finished && onFinalResults != null)
            AppButton(label: 'View Final Results', onPressed: onFinalResults)
          else
            AppButton(label: 'View Pairings', onPressed: onPairings),
          if (round != null && !controller.finished && !round.complete) ...[
            const SizedBox(height: 12),
            AppButton(
              label: 'Enter Results',
              outlined: true,
              onPressed: () =>
                  openChessRound(context, controller, round.number, title),
            ),
          ],
          const SizedBox(height: 20),
          const SectionTitle('Current round'),
          const SizedBox(height: 8),
          if (round == null)
            const InfoPanel('No round generated yet.')
          else
            for (final board in round.boards)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ChoiceCard(
                  title: board.isBye
                      ? '${controller.playerName(board.whitePlayerId)} • Bye'
                      : '${controller.playerName(board.whitePlayerId)} vs ${controller.playerName(board.blackPlayerId!)}',
                  subtitle: 'Board ${board.board}',
                  trailing: Text(
                    board.outcome?.label ?? '—',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onTap: () =>
                      openChessRound(context, controller, round.number, title),
                ),
              ),
          const InfoPanel(
            'Simplified Swiss • No repeat pairings • Colours balanced where possible.',
          ),
        ],
      );
    },
  );
}
