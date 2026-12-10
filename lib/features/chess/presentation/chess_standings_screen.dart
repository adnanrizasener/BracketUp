import 'package:flutter/material.dart';

import '../../../data/chess_integration.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../application/chess_controller.dart';
import '../domain/chess_standings_service.dart';

/// Live chess standings, recalculated from stored results on every change.
class ChessStandingsContent extends StatelessWidget {
  const ChessStandingsContent({super.key, required this.controller});
  final ChessController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, child) {
      if (!controller.ready) {
        return controller.loadError == null
            ? const Center(child: CircularProgressIndicator())
            : InfoPanel(controller.loadError!);
      }
      final settings = controller.state!.settings;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ChessStandingsTable(rows: controller.standings),
          const SizedBox(height: 16),
          if (controller.completedGames == 0)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: InfoPanel(
                'No results yet. Standings update when results are saved.',
              ),
            ),
          InfoPanel(
            'Ranked by points, then ${settings.tieBreaks.isEmpty ? 'starting rank' : '${ChessSettings.tieBreakLabel(settings.tieBreaks)}, then starting rank'}. '
            'Win 1 • Draw ½ • Loss 0 • Bye 1 (not a win). '
            'BH and SB count played games only; byes add nothing.',
          ),
        ],
      );
    },
  );
}

class ChessStandingsTable extends StatelessWidget {
  const ChessStandingsTable({super.key, required this.rows});
  final List<ChessStanding> rows;

  // Wide windows add games played, byes and the starting rank (the final
  // fallback after the tie-breaks).
  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.isWide(context);
    return AppTable(
      headers: [
        '#',
        'Player',
        'Pts',
        'Elo',
        if (wide) 'G',
        'W',
        'D',
        'L',
        if (wide) 'Bye',
        'BH',
        'SB',
        if (wide) 'Start',
      ],
      rows: [
        for (final row in rows)
          [
            '${row.rank}',
            row.player.name,
            formatChessPoints(row.points),
            row.player.elo?.toString() ?? '—',
            if (wide) '${row.played}',
            '${row.wins}',
            '${row.draws}',
            '${row.losses}',
            if (wide) '${row.byes}',
            formatChessPoints(row.buchholz),
            formatChessPoints(row.sonnebornBerger),
            if (wide) '${row.startingRank}',
          ],
      ],
    );
  }
}
