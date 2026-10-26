import 'package:flutter/material.dart';

import '../../app/navigation/app_navigation.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../../shared/widgets/competition_widgets.dart';
import '../competition/presentation/preview_session.dart';

class PlayersContent extends StatelessWidget {
  const PlayersContent({
    super.key,
    required this.competition,
    required this.session,
  });
  final CompetitionPreview competition;
  final PreviewSession session;

  Future<void> _add(BuildContext context) async {
    final name = await askPlayerName(context, competition.players);
    if (name != null) {
      competition.players.add(name);
      session.refresh();
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('${competition.players.length} participants'),
      const SizedBox(height: 16),
      for (final name in competition.players)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: PlayerTile(
            name: name,
            onTap: () => AppNavigation.open(
              context,
              PlayerProfileScreen(name: name, competition: competition),
            ),
          ),
        ),
      if (!competition.finished)
        AppButton(
          label: '+ Add Player',
          outlined: true,
          onPressed: competition.players.length >= 32
              ? null
              : () => _add(context),
        ),
    ],
  );
}

class PlayerProfileScreen extends StatelessWidget {
  const PlayerProfileScreen({
    super.key,
    required this.name,
    required this.competition,
  });
  final String name;
  final CompetitionPreview competition;
  @override
  Widget build(BuildContext context) => AppScaffold(
    title: 'Player Profile',
    subtitle: competition.name,
    footer: AppButton(
      label: 'Back',
      outlined: true,
      onPressed: () => Navigator.of(context).maybePop(),
    ),
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Text(
          name,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
      ),
      StatCards(
        competition.referenceData
            ? {'Played': '12', 'Wins': '9', 'Draws': '1', 'Losses': '2'}
            : {'Played': '—', 'Wins': '—', 'Draws': '—', 'Losses': '—'},
      ),
      if (competition.season && competition.referenceData)
        const InfoPanel('2.33 PPM'),
      const SectionTitle('Recent matches'),
      if (!competition.matches.any(
        (match) => match.home.contains(name) || match.away.contains(name),
      ))
        const InfoPanel('No recorded matches.'),
      for (final match in competition.matches.where(
        (match) => match.home.contains(name) || match.away.contains(name),
      ))
        MatchCard(match: match),
    ],
  );
}
