import 'package:flutter/material.dart';

import '../../../app/navigation/app_navigation.dart';
import '../../../data/chess_integration.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../application/chess_controller.dart';
import '../domain/chess_standings_service.dart';
import 'chess_round_details_screen.dart';

String chessPlayerLabel(ChessController controller, int id) {
  final player = controller.player(id);
  if (player == null) return 'Unknown player';
  return player.elo == null ? player.name : '${player.name} (${player.elo})';
}

/// Tab "Matches" of a chess tournament: the real Swiss pairings.
class ChessPairingsContent extends StatefulWidget {
  const ChessPairingsContent({
    super.key,
    required this.controller,
    required this.title,
  });
  final ChessController controller;
  final String title;
  @override
  State<ChessPairingsContent> createState() => _ChessPairingsContentState();
}

class _ChessPairingsContentState extends State<ChessPairingsContent> {
  int? _round;

  ChessController get controller => widget.controller;

  Future<void> _generate() async {
    final error = await controller.generateNextRound();
    if (!mounted) return;
    if (error == null) setState(() => _round = null);
    final message = error ?? controller.lastNotes.firstOrNull;
    if (message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _details(int round) => AppNavigation.open<void>(
    context,
    ChessRoundDetailsScreen(
      controller: controller,
      roundNumber: round,
      title: widget.title,
    ),
  );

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
      final selected = _round == null || _round! > state.rounds.length
          ? controller.currentRound
          : state.rounds[_round! - 1];
      final blocker = controller.generateBlocker;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ChoiceCard(
            title: selected == null
                ? 'Round 0 of ${controller.totalRounds}'
                : 'Round ${selected.number} of ${controller.totalRounds}',
            subtitle: selected == null
                ? 'No round generated yet'
                : selected.number == state.rounds.length
                ? (selected.complete
                      ? 'Current round • Complete'
                      : 'Current round • ${selected.pendingGames} result(s) pending')
                : 'Earlier round • ${selected.complete ? 'Complete' : 'Pending'}',
          ),
          if (state.rounds.length > 1) ...[
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final round in state.rounds)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text('R${round.number}'),
                        selected: round.number == selected?.number,
                        onSelected: (_) =>
                            setState(() => _round = round.number),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          const SectionTitle('Pairings'),
          if (selected == null)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: InfoPanel(
                'No pairings yet. Generate round 1 to pair the players.',
              ),
            ),
          if (selected != null)
            for (final board in selected.boards)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: ChoiceCard(
                  title: board.isBye
                      ? '${controller.playerName(board.whitePlayerId)} • Bye'
                      : '${controller.playerName(board.whitePlayerId)} vs ${controller.playerName(board.blackPlayerId!)}',
                  subtitle: board.isBye
                      ? 'Board ${board.board} • Bye • +1 point (not a win)'
                      : 'Board ${board.board} • White: ${chessPlayerLabel(controller, board.whitePlayerId)} '
                            '${_points(board.whitePlayerId)} • Black: ${chessPlayerLabel(controller, board.blackPlayerId!)} '
                            '${_points(board.blackPlayerId!)}',
                  trailing: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      board.outcome?.label ?? '—',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  onTap: () => _details(selected.number),
                ),
              ),
          const SizedBox(height: 16),
          if (!controller.finished) ...[
            AppButton(
              label: controller.busy ? 'Generating…' : 'Generate Next Round',
              outlined: true,
              onPressed: blocker == null && !controller.busy ? _generate : null,
            ),
            if (blocker != null) ...[
              const SizedBox(height: 12),
              InfoPanel(blocker),
            ],
            const SizedBox(height: 12),
          ],
          AppButton(
            label: 'Round Details',
            onPressed: selected == null
                ? null
                : () => _details(selected.number),
          ),
        ],
      );
    },
  );

  String _points(int id) {
    final row = controller.standingOf(id);
    return row == null ? '' : '(${formatChessPoints(row.points)} pts)';
  }
}
