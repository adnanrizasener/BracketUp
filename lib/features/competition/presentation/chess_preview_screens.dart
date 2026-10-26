import 'package:flutter/material.dart';

import '../../../app/navigation/app_navigation.dart';
import '../../../shared/widgets/app_scaffold.dart';
import 'preview_session.dart';

/// These screens render reference data only. No Chess engine is imported.
class ChessPairingsContent extends StatelessWidget {
  const ChessPairingsContent({
    super.key,
    required this.competition,
    required this.session,
  });
  final CompetitionPreview competition;
  final PreviewSession session;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ChoiceCard(
        title: competition.referenceData ? 'Round 3 of 5' : 'Round 1',
        subtitle: 'Current round',
      ),
      const SizedBox(height: 12),
      const SectionTitle('Pairings'),
      if (competition.referenceData)
        for (final pairing in [
          'Ahmet vs Veli',
          'Mehmet vs Osman',
          'İhsan vs Efe',
        ])
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: ChoiceCard(
              title: pairing,
              subtitle: 'White / Black',
              onTap: () => AppNavigation.open(
                context,
                ChessRoundDetailsScreen(
                  competition: competition,
                  session: session,
                ),
              ),
            ),
          ),
      if (!competition.referenceData) const InfoPanel('No pairings yet.'),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: () => AppNavigation.open(
          context,
          ChessRoundDetailsScreen(competition: competition, session: session),
        ),
        child: const Text('Round Details'),
      ),
    ],
  );
}

class ChessRoundDetailsScreen extends StatefulWidget {
  const ChessRoundDetailsScreen({
    super.key,
    required this.competition,
    required this.session,
  });
  final CompetitionPreview competition;
  final PreviewSession session;
  @override
  State<ChessRoundDetailsScreen> createState() =>
      _ChessRoundDetailsScreenState();
}

class _ChessRoundDetailsScreenState extends State<ChessRoundDetailsScreen> {
  final _results = ['1–0', '½–½', '0–1'];
  bool _dirty = false;
  @override
  Widget build(BuildContext context) => UnsavedChanges(
    dirty: _dirty,
    child: AppScaffold(
      title: 'Chess Round Details',
      subtitle: '${widget.competition.name} • Round 3',
      footer: PageActions(
        label: 'Save Round',
        onNext: widget.competition.finished
            ? null
            : () {
                widget.session.refresh();
                Navigator.pop(context);
              },
      ),
      children: [
        const SectionTitle('Results'),
        if (widget.competition.referenceData)
          for (var index = 0; index < 3; index++)
            DropdownButtonFormField<String>(
              initialValue: _results[index],
              decoration: InputDecoration(
                labelText: [
                  'Ahmet vs Veli',
                  'Mehmet vs Osman',
                  'İhsan vs Efe',
                ][index],
              ),
              items: [
                for (final value in ['1–0', '½–½', '0–1', 'Bye'])
                  DropdownMenuItem(value: value, child: Text(value)),
              ],
              onChanged: widget.competition.finished
                  ? null
                  : (value) => setState(() {
                      _results[index] = value!;
                      _dirty = true;
                    }),
            )
        else
          const InfoPanel('No round results available.'),
        const InfoPanel(
          'Record round results. Byes follow the configured tournament rules.',
        ),
      ],
    ),
  );
}
