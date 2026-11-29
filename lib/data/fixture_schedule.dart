/// Stable roster-order teams. No shuffle or clock-dependent assignments.
List<List<int>> fixtureTeams(List<int> players, int teamSize) {
  if (teamSize < 1 ||
      players.length < teamSize * 2 ||
      players.length % teamSize != 0) {
    throw StateError(
      'Fixtures require at least two complete teams. Add players to complete each team.',
    );
  }
  return [
    for (var i = 0; i < players.length; i += teamSize)
      players.sublist(i, i + teamSize),
  ];
}

class FixtureAssignment {
  const FixtureAssignment(this.round, this.slot, this.home, this.away);
  final int round;
  final int slot;
  final List<int> home;
  final List<int> away;
  bool get bye => away.isEmpty;
}

/// Circle method: every team meets once, with one rest per round for odd counts.
List<FixtureAssignment> leagueSchedule(List<List<int>> teams) {
  final ring = <List<int>?>[...teams, if (teams.length.isOdd) null];
  final fixtures = <FixtureAssignment>[];
  for (var round = 1; round < ring.length; round++) {
    for (var slot = 0; slot < ring.length ~/ 2; slot++) {
      final a = ring[slot];
      final b = ring[ring.length - 1 - slot];
      fixtures.add(
        FixtureAssignment(
          round,
          slot,
          a ?? b!,
          a == null || b == null ? [] : b,
        ),
      );
    }
    ring.insert(1, ring.removeLast());
  }
  return fixtures;
}

/// First round has enough byes to leave a power-of-two set of advancing teams.
List<FixtureAssignment> knockoutSchedule(List<List<int>> teams, int round) {
  var size = 2;
  while (size < teams.length) {
    size *= 2;
  }
  final byes = size - teams.length;
  final result = <FixtureAssignment>[];
  var index = 0;
  for (; index < byes; index++) {
    result.add(FixtureAssignment(round, result.length, teams[index], []));
  }
  while (index < teams.length) {
    result.add(
      FixtureAssignment(round, result.length, teams[index], teams[index + 1]),
    );
    index += 2;
  }
  return result;
}
