import 'package:flutter/material.dart';

import '../../../shared/widgets/app_scaffold.dart';
import 'preview_session.dart';

class StandingsContent extends StatelessWidget {
  const StandingsContent({super.key, required this.competition});
  final CompetitionPreview competition;

  @override
  Widget build(BuildContext context) {
    final chess = competition.chess;
    final free = competition.freePlay;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTable(
          headers: chess
              ? ['# Player', 'Pts', 'W', 'D', 'L']
              : free
              ? ['# Player', 'P', 'W', 'L', 'Win %']
              : ['# Player', 'P', 'W', 'D', competition.season ? 'PPM' : 'Pts'],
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
              : [
                  for (final name in competition.players)
                    [name, '—', '—', '—', '—'],
                ],
        ),
        const SizedBox(height: 16),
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
              : 'Round Robin standings.',
        ),
      ],
    );
  }
}

class FinalResultsContent extends StatelessWidget {
  const FinalResultsContent({super.key, required this.competition});
  final CompetitionPreview competition;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (competition.referenceData && competition.season)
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
              Text('Mehmet', style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 8),
              const Text('2.33 PPM'),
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
      SectionTitle(
        competition.freePlay ? 'Final statistics' : 'Final standings',
      ),
      const SizedBox(height: 12),
      StandingsContent(competition: competition),
    ],
  );
}
