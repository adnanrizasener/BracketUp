import 'package:flutter/material.dart';

import '../../app/navigation/app_navigation.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../competition/presentation/competition_screen.dart';
import '../competition/presentation/preview_session.dart';

class ArchiveScreen extends StatelessWidget {
  const ArchiveScreen({super.key, required this.session});
  final PreviewSession session;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, child) => AppScaffold(
      title: 'Archive',
      subtitle: 'Completed competitions',
      footer: AppButton(
        label: 'Back',
        outlined: true,
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      children: [
        for (final competition in session.competitions.where(
          (item) => item.finished,
        ))
          ChoiceCard(
            title: competition.name,
            subtitle: '${competition.game} • Finished',
            onTap: () => AppNavigation.open(
              context,
              CompetitionScreen(
                session: session,
                competition: competition,
                initialTab: 0,
                showFinalResults: true,
              ),
            ),
          ),
        const InfoPanel(
          'Finished competitions open in read-only results view.',
        ),
      ],
    ),
  );
}
