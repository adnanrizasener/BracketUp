import 'package:flutter/material.dart';

import '../../../app/navigation/app_navigation.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../../players/player_screens.dart';
import 'preview_session.dart';
import '../../../data/tournament_repository.dart';
import '../../chess/application/chess_controller.dart';
import '../../chess/presentation/chess_settings_screen.dart';

class CompetitionSettingsScreen extends StatelessWidget {
  const CompetitionSettingsScreen({
    super.key,
    required this.competition,
    required this.session,
    this.chess,
  });
  final CompetitionPreview competition;
  final PreviewSession session;

  /// Present for chess tournaments: rules are the chess settings.
  final ChessController? chess;

  Future<void> _editRules(BuildContext context) async {
    if (competition.chess && chess?.ready == true) {
      await openChessSettings(context, chess!);
      return;
    }
    if (competition.chess || competition.matches.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Rules'),
          content: Text(
            competition.chess ? 'Chess rules are managed separately.' : 'Rules and scoring are locked after the first match. Existing results must retain their original rules.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return;
    }
    final controllers = [
      competition.winPoints,
      competition.drawPoints,
      competition.lossPoints,
    ].map((value) => TextEditingController(text: value)).toList();
    var winnerOnly = competition.winnerOnly;
    var showStats = competition.showStats;
    final form = GlobalKey<FormState>();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Rules'),
          content: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(competition.summary),
                  for (var i = 0; i < controllers.length; i++)
                    TextFormField(
                      controller: controllers[i],
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: [
                          'Win points',
                          'Draw points',
                          'Loss points',
                        ][i],
                      ),
                      validator: (text) {
                        final value = int.tryParse(text ?? '');
                        return value == null || value < 0 || value > 1000000
                            ? 'Enter a whole number from 0 to 1000000'
                            : null;
                      },
                    ),
                  if (competition.game == 'Custom Game')
                    SwitchListTile(
                      title: const Text('Winner only'),
                      value: winnerOnly,
                      onChanged: (value) => setState(() => winnerOnly = value),
                    ),
                  if (competition.freePlay)
                    SwitchListTile(
                      title: const Text('Show statistics'),
                      value: showStats,
                      onChanged: (value) => setState(() => showStats = value),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (!form.currentState!.validate()) return;
                try {
                  await session.updateDetails(
                    competition,
                    winnerOnly: winnerOnly,
                    showStats: showStats,
                    winPoints: controllers[0].text,
                    drawPoints: controllers[1].text,
                    lossPoints: controllers[2].text,
                  );
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(_failure(error))));
                  }
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    for (final controller in controllers) {
      controller.dispose();
    }
  }

  static String _failure(Object error) {
    final cause = error is TournamentStorageException ? error.cause : error;
    return cause is StateError
        ? cause.message
        : 'Could not save competition. Please try again.';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, child) => AppScaffold(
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
                    chess: chess,
                  ),
                );
                if (finished == true && context.mounted) Navigator.pop(context);
              },
      ),
      children: [
        ChoiceCard(
          title: 'Competition details',
          subtitle: 'Name and game mode',
          onTap: competition.finished
              ? null
              : () async {
                  final controller = TextEditingController(
                    text: competition.name,
                  );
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
          subtitle: competition.chess
              ? 'Rounds, pairing and tie-breaks'
              : competition.matches.isEmpty
              ? 'Configured rules'
              : 'Locked after first match',
          onTap: competition.finished ? null : () => _editRules(context),
        ),
        ChoiceCard(
          title: 'Competition status',
          subtitle: competition.finished ? 'Completed' : 'Active',
        ),
      ],
    ),
  );
}

class FinishCompetitionScreen extends StatelessWidget {
  const FinishCompetitionScreen({
    super.key,
    required this.competition,
    required this.session,
    this.chess,
  });
  final CompetitionPreview competition;
  final PreviewSession session;
  final ChessController? chess;

  /// Chess: every generated game needs a result before finishing.
  String? get _chessBlocker {
    final controller = chess;
    if (!competition.chess || controller == null) return null;
    if (!controller.ready) return 'Chess data is loading.';
    final round = controller.currentRound;
    if (round != null && !round.complete) {
      return 'Enter every result of round ${round.number} before finishing (${round.pendingGames} pending).';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: 'Finish Competition',
    subtitle: 'Confirm end of ${competition.season ? 'season' : 'competition'}',
    footer: PageActions(
      backLabel: 'Cancel',
      label: 'Finish',
      onNext: competition.finished || _chessBlocker != null
          ? null
          : () async {
              try {
                await session.updateDetails(competition, finished: true);
                if (context.mounted) Navigator.pop(context, true);
              } catch (error) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(CompetitionSettingsScreen._failure(error)),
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
      if (competition.chess && chess != null && chess!.ready) ...[
        InfoPanel(
          '${chess!.generatedRounds} of ${chess!.totalRounds} rounds generated. '
          '${chess!.allRoundsPlayed ? 'All rounds are complete.' : 'Finishing now ends the tournament early.'} '
          'The champion is the leader of the final chess standings.',
        ),
        if (_chessBlocker != null) InfoPanel(_chessBlocker!),
      ],
    ],
  );
}
