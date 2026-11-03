import 'package:flutter/material.dart';

import '../../../app/navigation/app_navigation.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../../players/player_screens.dart';
import 'preview_session.dart';

class CompetitionSettingsScreen extends StatelessWidget {
  const CompetitionSettingsScreen({
    super.key,
    required this.competition,
    required this.session,
  });
  final CompetitionPreview competition;
  final PreviewSession session;

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: 'Competition Settings',
    subtitle: competition.name,
    footer: PageActions(
      label: 'Finish',
      onNext: competition.finished
          ? null
          : () async {
              final finished = await AppNavigation.open<bool>(
                context,
                FinishCompetitionScreen(
                  competition: competition,
                  session: session,
                ),
              );
              if (finished == true && context.mounted) Navigator.pop(context);
            },
    ),
    children: [
      ChoiceCard(
        title: 'Competition details',
        subtitle: 'Name and game mode',
        onTap: () async {
          final controller = TextEditingController(text: competition.name);
          final name = await showDialog<String>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Competition details'),
              content: TextField(
                controller: controller,
                maxLength: 60,
                decoration: const InputDecoration(
                  labelText: 'Competition name',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    if (controller.text.trim().isNotEmpty) {
                      Navigator.pop(context, controller.text.trim());
                    }
                  },
                  child: const Text('Save'),
                ),
              ],
            ),
          );
          if (name != null) {
            try {
              await session.updateDetails(competition, name: name);
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Could not save competition. Please try again.',
                    ),
                  ),
                );
              }
            }
          }
          await Future<void>.delayed(const Duration(milliseconds: 300));
          controller.dispose();
        },
      ),
      ChoiceCard(
        title: 'Players',
        subtitle: 'Manage participant list',
        onTap: () => AppNavigation.open(
          context,
          ListenableBuilder(
            listenable: session,
            builder: (context, child) => AppScaffold(
              title: 'Players',
              footer: AppButton(
                label: 'Back',
                outlined: true,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              children: [
                PlayersContent(competition: competition, session: session),
              ],
            ),
          ),
        ),
      ),
      ChoiceCard(
        title: 'Rules',
        subtitle: competition.matches.isEmpty
            ? 'Configured rules'
            : 'Locked after first match',
        onTap: () => showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Rules'),
            content: Text(
              '${competition.summary}\nWin ${competition.winPoints} • Draw ${competition.drawPoints} • Loss ${competition.lossPoints}'
              '${competition.season ? '\nRanking: PPM • Minimum matches: 10' : ''}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
      ChoiceCard(
        title: 'Competition status',
        subtitle: competition.finished ? 'Completed' : 'Active',
      ),
    ],
  );
}

class FinishCompetitionScreen extends StatelessWidget {
  const FinishCompetitionScreen({
    super.key,
    required this.competition,
    required this.session,
  });
  final CompetitionPreview competition;
  final PreviewSession session;

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: 'Finish Competition',
    subtitle: 'Confirm end of ${competition.season ? 'season' : 'competition'}',
    footer: PageActions(
      backLabel: 'Cancel',
      label: 'Finish',
      onNext: competition.finished
          ? null
          : () async {
              try {
                await session.updateDetails(competition, finished: true);
                if (context.mounted) Navigator.pop(context, true);
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Could not finish competition. Please try again.',
                      ),
                    ),
                  );
                }
              }
            },
    ),
    children: [
      ChoiceCard(title: competition.name, subtitle: competition.summary),
      const InfoPanel('After finishing, matches and results become read-only.'),
      if (competition.season)
        const InfoPanel(
          'A champion is shown only if at least one player has 10 completed matches.',
        ),
      if (competition.freePlay)
        const InfoPanel('Free Play has no required champion.'),
      if (competition.format == 'Knockout')
        const InfoPanel('The winner is determined by the elimination bracket.'),
    ],
  );
}
