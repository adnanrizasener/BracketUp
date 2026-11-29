import 'tournament.dart';

/// Derived from completed results; never persisted as a second source of truth.
class Standing {
  Standing(this.player);
  final TournamentPlayer player;
  int played = 0;
  int wins = 0;
  int draws = 0;
  int losses = 0;
  int scored = 0;
  int conceded = 0;
  int points = 0;
  int get difference => scored - conceded;
  double get ppm => played == 0 ? 0 : points / played;
  double get winRate => played == 0 ? 0 : wins / played;
  bool get seasonEligible => played >= 10;
}

List<Standing> calculateStandings(CompetitionPreview tournament) {
  if (tournament.chess) {
    return []; // Chess tie-breaks belong to the chess engine.
  }
  final rows = {
    for (final player in tournament.playerRecords) player.id: Standing(player),
  };
  final winPoints = int.tryParse(tournament.winPoints) ?? 3;
  final drawPoints = int.tryParse(tournament.drawPoints) ?? 1;
  final lossPoints = int.tryParse(tournament.lossPoints) ?? 0;
  for (final match in tournament.matches) {
    if (match.status != 'completed') continue;
    if (match.winnerSide == null &&
        (match.homeScore == null || match.awayScore == null)) {
      continue;
    }
    final sides = [match.homePlayerIds, match.awayPlayerIds];
    if (sides.any((side) => side.isEmpty) ||
        [...sides[0], ...sides[1]].any((id) => !rows.containsKey(id))) {
      continue;
    }
    final winner =
        match.winnerSide ??
        (match.homeScore == match.awayScore
            ? -1
            : match.homeScore! > match.awayScore!
            ? 0
            : 1);
    for (var side = 0; side < 2; side++) {
      for (final id in sides[side]) {
        final row = rows[id]!;
        row.played++;
        // Temporary teams: each participant receives the team's result and score.
        if (match.homeScore != null && match.awayScore != null) {
          row.scored += side == 0 ? match.homeScore! : match.awayScore!;
          row.conceded += side == 0 ? match.awayScore! : match.homeScore!;
        }
        if (winner == -1) {
          row.draws++;
          row.points += drawPoints;
        } else if (winner == side) {
          row.wins++;
          row.points += winPoints;
        } else {
          row.losses++;
          row.points += lossPoints;
        }
      }
    }
  }
  // Compare fractions exactly, without rounding displayed PPM or percentages.
  int ratio(int a, int ap, int b, int bp) =>
      (BigInt.from(b) * BigInt.from(ap == 0 ? 1 : ap)).compareTo(
        BigInt.from(a) * BigInt.from(bp == 0 ? 1 : bp),
      );
  final standings = rows.values.toList();
  standings.sort((a, b) {
    int order;
    if (tournament.season) {
      order = (b.seasonEligible ? 1 : 0).compareTo(a.seasonEligible ? 1 : 0);
      if (order == 0) order = ratio(a.points, a.played, b.points, b.played);
      if (order == 0) {
        order = ratio(a.difference, a.played, b.difference, b.played);
      }
      if (order == 0) order = ratio(a.wins, a.played, b.wins, b.played);
    } else if (tournament.freePlay) {
      order = ratio(a.wins, a.played, b.wins, b.played);
    } else {
      order = b.points.compareTo(a.points);
      if (order == 0) order = b.difference.compareTo(a.difference);
      if (order == 0) order = b.scored.compareTo(a.scored);
    }
    if (order == 0) {
      order = a.player.name.toLowerCase().compareTo(
        b.player.name.toLowerCase(),
      );
    }
    if (order == 0) order = a.player.id.compareTo(b.player.id);
    return order;
  });
  return standings;
}

/// A champion is only declared for formats whose ranking is implemented here.
Standing? finalChampion(CompetitionPreview tournament) {
  if (!tournament.finished ||
      tournament.chess ||
      tournament.freePlay ||
      tournament.matches.any((m) => m.status == 'scheduled')) {
    return null;
  }
  if (tournament.format == 'Knockout') {
    final finalMatch = knockoutFinal(tournament);
    if (finalMatch == null) return null;
    final side =
        finalMatch.winnerSide ??
        (finalMatch.homeScore! > finalMatch.awayScore! ? 0 : 1);
    final ids = side == 0 ? finalMatch.homePlayerIds : finalMatch.awayPlayerIds;
    return calculateStandings(tournament)
        .where((row) => ids.contains(row.player.id))
        .firstOrNull;
  }
  final ranked = calculateStandings(tournament)
      .where((row) => tournament.season ? row.seasonEligible : row.played > 0)
      .toList();
  return ranked.isEmpty ? null : ranked.first;
}

MatchPreview? knockoutFinal(CompetitionPreview tournament) {
  final fixtures = tournament.matches.where((m) => m.fixture).toList()
    ..sort((a, b) => a.roundNumber!.compareTo(b.roundNumber!));
  if (fixtures.isEmpty) return null;
  final last = fixtures
      .where((m) => m.roundNumber == fixtures.last.roundNumber)
      .toList();
  if (last.length != 1 || last.single.status != 'completed') return null;
  return last.single;
}
