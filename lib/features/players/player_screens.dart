import 'package:flutter/material.dart';

import '../../data/standings.dart';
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
      try {
        await session.addPlayer(competition, name);
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not add player. Please try again.'),
            ),
          );
        }
      }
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
          onPressed:
              competition.players.length >= 32 ||
                  competition.matches.any((m) => m.fixture)
              ? null
              : () => _add(context),
        ),
      if (!competition.finished && competition.matches.any((m) => m.fixture))
        const InfoPanel('The roster is locked after fixture generation.'),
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
  Widget build(BuildContext context) {
    final standings = calculateStandings(competition)
        .where((row) => row.player.name == name);
    final stats = standings.isEmpty ? null : standings.single;
    bool involved(MatchPreview match) {
      final players = competition.playerRecords.where((p) => p.name == name);
      if (players.isNotEmpty) {
        return [
          ...match.homePlayerIds,
          ...match.awayPlayerIds,
        ].contains(players.single.id);
      }
      return match.home.split(' + ').contains(name) ||
          match.away.split(' + ').contains(name);
    }

    return AppScaffold(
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
              : {
                  'Played': '${stats?.played ?? 0}',
                  'Wins': '${stats?.wins ?? 0}',
                  'Draws': '${stats?.draws ?? 0}',
                  'Losses': '${stats?.losses ?? 0}',
                },
        ),
        if (competition.season && (competition.referenceData || stats != null))
          InfoPanel(
            '${competition.referenceData ? '2.33' : stats!.ppm.toStringAsFixed(2)} PPM',
          ),
        const SectionTitle('Recent matches'),
        if (!competition.matches.any(involved))
          const InfoPanel('No recorded matches.'),
        for (final match in competition.matches.where(involved))
          MatchCard(match: match),
      ],
    );
  }
}
