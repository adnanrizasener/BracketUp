import 'package:flutter/material.dart';

import '../../app/navigation/app_navigation.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../competition/presentation/competition_screen.dart';
import '../competition/presentation/preview_session.dart';
import 'selectable_competitions.dart';

class ArchiveScreen extends StatelessWidget {
  const ArchiveScreen({super.key, required this.session});
  final PreviewSession session;

  @override
  Widget build(BuildContext context) => SelectableCompetitions(
    session: session,
    archived: true,
    subtitle: (competition) => '${competition.game} • Finished',
    onOpen: (context, competition) => AppNavigation.open(
      context,
      CompetitionScreen(
        session: session,
        competition: competition,
        initialTab: 0,
        showFinalResults: true,
      ),
    ),
    builder: (context, cards, deleteButton, deleting) => PopScope(
      canPop: !deleting,
      child: AppScaffold(
        title: 'Archive',
        subtitle: 'Completed competitions',
        actions: [deleteButton],
        footer: AppButton(
          label: 'Back',
          outlined: true,
          onPressed: deleting ? null : () => Navigator.of(context).maybePop(),
        ),
        children: [
          ...cards,
          if (cards.isEmpty)
            const InfoPanel('No archived competitions yet.')
          else
            const InfoPanel(
              'Finished competitions open in read-only results view.',
            ),
        ],
      ),
    ),
  );
}
