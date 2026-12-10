import 'package:flutter/material.dart';

import '../../../shared/widgets/app_scaffold.dart';
import '../../../data/standings.dart';
import 'preview_session.dart';

class StandingsContent extends StatelessWidget {
  const StandingsContent({super.key, required this.competition});
  final CompetitionPreview competition;

  @override
  Widget build(BuildContext context) {
    final chess = competition.chess;
    final free = competition.freePlay;
    final calculated = calculateStandings(competition);
    final ranked = calculated
        .where((row) => !competition.season || row.seasonEligible)
        .toList();
    // Phones keep the compact columns; wide windows add the remaining totals
    // (score columns only when results carry scores).
    final wide = AppLayout.isWide(context);
    final scores = wide && !competition.winnerOnly;
    final columns = <(String, String Function(Standing))>[
      ('P', (row) => '${row.played}'),
      ('W', (row) => '${row.wins}'),
      if (!free || scores) ('D', (row) => '${row.draws}'),
      if (free || wide) ('L', (row) => '${row.losses}'),
      if (scores) ...[
        ('For', (row) => '${row.scored}'),
        ('Agst', (row) => '${row.conceded}'),
        (
          '+/-',
          (row) =>
              row.difference > 0 ? '+${row.difference}' : '${row.difference}',
        ),
      ],
      if (free)
        ('Win %', (row) => '${(row.winRate * 100).round()}%')
      else ...[
        if (!competition.season || wide) ('Pts', (row) => '${row.points}'),
        if (competition.season) ('PPM', (row) => row.ppm.toStringAsFixed(2)),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTable(
          headers: chess
              ? ['# Player', 'Pts', 'W', 'D', 'L']
              : competition.referenceData
              ? (free
                    ? ['# Player', 'P', 'W', 'L', 'Win %']
                    : [
                        '# Player',
                        'P',
                        'W',
                        'D',
                        competition.season ? 'PPM' : 'Pts',
                      ])
              : ['# Player', for (final column in columns) column.$1],
          rows: competition.referenceData
              ? (chess
                    ? const [
                        ['1 Ahmet', '2.5', '2', '1', '0'],
                        ['2 Efe', '2.0', '2', '0', '1'],
                        ['3 Mehmet', '2.0', '1', '2', '0'],
                        ['4 Veli', '1.5', '1', '1', '1'],
                        ['5 İhsan', '1.0', '1', '0', '2'],
                        ['6 Osman', '0.5', '0', '1', '2'],
                      ]
                    : free
                    ? const [
                        ['1 Ahmet', '12', '9', '3', '75%'],
                        ['2 Osman', '10', '6', '4', '60%'],
                        ['3 Veli', '8', '3', '5', '38%'],
                        ['4 Mehmet', '6', '1', '5', '17%'],
                      ]
                    : const [
                        ['1 Mehmet', '12', '9', '1', '2.33'],
                        ['2 Ahmet', '20', '14', '3', '2.25'],
                        ['3 Veli', '18', '11', '3', '2.00'],
                        ['4 İhsan', '15', '8', '2', '1.73'],
                      ])
              : chess
              ? [
                  for (final name in competition.players)
                    [name, '\u2014', '\u2014', '\u2014', '\u2014'],
                ]
              : [
                  for (var index = 0; index < ranked.length; index++)
                    [
                      '${index + 1} ${ranked[index].player.name}',
                      for (final column in columns) column.$2(ranked[index]),
                    ],
                ],
        ),
        const SizedBox(height: 16),
        if (!competition.referenceData &&
            !chess &&
            !competition.matches.any((match) => match.status == 'completed'))
          const InfoPanel('No completed matches yet.'),
        if (!competition.referenceData &&
            competition.season &&
            calculated.any((row) => !row.seasonEligible)) ...[
          const SectionTitle('Not Eligible \u2022 Fewer than 10 matches'),
          for (final row in calculated.where((row) => !row.seasonEligible)) ...[
            const SizedBox(height: 8),
            ChoiceCard(
              title: row.player.name,
              subtitle:
                  '${row.played} played \u2022 ${row.ppm.toStringAsFixed(2)} PPM',
            ),
          ],
          const SizedBox(height: 16),
        ],
        if (competition.referenceData && competition.season) ...[
          const SectionTitle('Not Eligible • Fewer than 10 matches'),
          const SizedBox(height: 8),
          const ChoiceCard(title: 'Efe', subtitle: '6 played'),
          const SizedBox(height: 8),
          const ChoiceCard(title: 'Osman', subtitle: '8 played'),
          const SizedBox(height: 16),
        ],
        InfoPanel(
          chess
              ? 'Chess tie-breaks depend on configured rules: Buchholz and Sonneborn–Berger.'
              : free
              ? 'Statistics, not a mandatory league table. Ranking is optional.'
              : competition.season
              ? 'Ranked by PPM. Ties: differential per match, then win rate. No eligible player means no champion.'
              : competition.format == 'Knockout'
              ? 'The winner is determined by the elimination bracket.'
              : 'Round Robin standings. Ties: score difference, then scores for, then name and player ID.',
        ),
      ],
    );
  }
}

class FinalResultsContent extends StatelessWidget {
  const FinalResultsContent({super.key, required this.competition});
  final CompetitionPreview competition;
  @override
  Widget build(BuildContext context) {
    final winner = finalChampion(competition);
    final finalMatch = competition.finished && competition.format == 'Knockout'
        ? knockoutFinal(competition)
        : null;
    final champion = finalMatch != null
        ? (finalMatch.winnerSide == 0 ||
                  (finalMatch.winnerSide == null &&
                      finalMatch.homeScore! > finalMatch.awayScore!)
              ? finalMatch.home
              : finalMatch.away)
        : competition.referenceData && competition.season
        ? 'Mehmet'
        : winner?.player.name;
    final ppm = competition.referenceData
        ? '2.33'
        : winner?.ppm.toStringAsFixed(2) ?? '';
    final completed = competition.matches
        .where((m) => m.status == 'completed')
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (champion != null)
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
                  champion,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  competition.format == 'Knockout'
                      ? 'Knockout winner'
                      : competition.season
                      ? '$ppm PPM'
                      : '${winner?.points ?? 0} points',
                ),
              ],
            ),
          )
        else
          InfoPanel(
            competition.freePlay
                ? 'Free Play completed. No champion is required.'
                : 'Competition completed. Results are read-only.',
          ),
        const SizedBox(height: 20),
        ChoiceCard(title: competition.name, subtitle: competition.summary),
        InfoPanel(
          '$completed completed matches • ${competition.players.length} players',
        ),
        const SizedBox(height: 12),
        SectionTitle(
          competition.freePlay ? 'Final statistics' : 'Final standings',
        ),
        const SizedBox(height: 12),
        StandingsContent(competition: competition),
      ],
    );
  }
}
