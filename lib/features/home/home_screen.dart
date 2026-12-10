import 'package:flutter/material.dart';

import '../../app/navigation/app_navigation.dart';
import '../../app/theme/theme_controller.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../competition/presentation/competition_screen.dart';
import '../competition/presentation/preview_session.dart';
import '../create_competition/create_competition_screen.dart';
import '../settings/settings_screen.dart';
import 'archive_screen.dart';
import 'selectable_competitions.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.session,
    required this.themeController,
  });
  final PreviewSession session;
  final ThemeController themeController;

  Future<void> _create(BuildContext context) async {
    final competition = await AppNavigation.open<CompetitionPreview>(
      context,
      CreateCompetitionScreen(onCreate: session.create),
    );
    if (competition == null) return;
    if (context.mounted) {
      AppNavigation.open(
        context,
        CompetitionScreen(session: session, competition: competition),
      );
    }
  }

  @override
  Widget build(BuildContext context) => SelectableCompetitions(
    session: session,
    archived: false,
    subtitle: (competition) =>
        '${competition.game} • ${competition.chess
            ? 'Swiss'
            : competition.freePlay
            ? 'Free Play'
            : '${competition.teamSize}v${competition.teamSize}'}',
    onOpen: (context, competition) => AppNavigation.open(
      context,
      CompetitionScreen(session: session, competition: competition),
    ),
    builder: (context, cards, deleteButton, deleting) {
      return AppScaffold(
        title: 'My Competitions',
        showBack: false,
        actions: [
          deleteButton,
          IconButton(
            tooltip: 'App Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: deleting
                ? null
                : () => AppNavigation.open(
                    context,
                    SettingsScreen(
                      themeController: themeController,
                      session: session,
                    ),
                  ),
          ),
        ],
        footer: AppButton(
          label: '+ New Competition',
          onPressed: session.loading || deleting
              ? null
              : () => _create(context),
        ),
        children: [
          const ChoiceCard(
            title: 'Active',
            subtitle: 'Your ongoing competitions',
            selected: true,
          ),
          if (session.loading) const Center(child: CircularProgressIndicator()),
          if (session.loadError != null) ...[
            InfoPanel(session.loadError!),
            AppButton(label: 'Retry', onPressed: session.load),
          ],
          if (!session.loading && session.loadError == null && cards.isEmpty)
            const InfoPanel(
              'No competitions yet. Create your first competition to get started.',
            ),
          ...cards,
          ChoiceCard(
            title: 'Completed',
            subtitle: 'Open archive',
            onTap: deleting
                ? null
                : () => AppNavigation.open(
                    context,
                    ArchiveScreen(session: session),
                  ),
          ),
        ],
      );
    },
  );
}
