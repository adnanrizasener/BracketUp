import 'package:bracketup/data/standings.dart';
import 'package:bracketup/data/tournament.dart';
import 'package:flutter_test/flutter_test.dart';

CompetitionPreview competition({
  String format = 'League',
  String win = '3',
  String draw = '1',
  String loss = '0',
}) => CompetitionPreview(
  name: 'Cup',
  game: 'Football',
  format: format,
  winPoints: win,
  drawPoints: draw,
  lossPoints: loss,
  playerRecords: const [
    TournamentPlayer(id: 1, tournamentId: 1, name: 'Zed'),
    TournamentPlayer(id: 2, tournamentId: 1, name: 'Ada'),
    TournamentPlayer(id: 3, tournamentId: 1, name: 'Ece'),
    TournamentPlayer(id: 4, tournamentId: 1, name: 'Bea'),
  ],
);

MatchPreview match(
  int home,
  int away,
  int homeScore,
  int awayScore, {
  String status = 'completed',
}) => MatchPreview(
  home: '',
  away: '',
  homePlayerIds: [home],
  awayPlayerIds: [away],
  homeScore: homeScore,
  awayScore: awayScore,
  status: status,
);

void main() {
  test('empty standings have zero totals and deterministic name ordering', () {
    final rows = calculateStandings(competition());
    expect(rows.map((r) => r.player.name), ['Ada', 'Bea', 'Ece', 'Zed']);
    expect(
      rows.every((r) => r.played == 0 && r.points == 0 && r.ppm == 0),
      isTrue,
    );
  });

  test(
    'league ties use goal difference, goals for, then name and stable ID',
    () {
      final tournament = competition(win: '0', draw: '0', loss: '0');
      tournament.matches.addAll([match(1, 3, 4, 1), match(2, 4, 3, 0)]);
      var rows = calculateStandings(tournament);
      expect(rows.map((r) => r.player.id), [1, 2, 3, 4]);
      tournament.matches
        ..clear()
        ..addAll([match(1, 3, 3, 0), match(2, 4, 3, 0)]);
      rows = calculateStandings(tournament);
      expect(rows.map((r) => r.player.id), [2, 1, 4, 3]);
      tournament.replacePlayers(const [
        TournamentPlayer(id: 9, tournamentId: 1, name: 'Ada'),
        TournamentPlayer(id: 2, tournamentId: 1, name: 'ADA'),
      ]);
      tournament.matches.clear();
      expect(calculateStandings(tournament).map((r) => r.player.id), [2, 9]);
    },
  );

  test('season ranks eligible players by PPM then differential per match', () {
    final tournament = competition(format: 'Season Tracker');
    for (var i = 0; i < 10; i++) {
      tournament.matches.addAll([match(1, 3, 3, 0), match(2, 3, 2, 0)]);
    }
    tournament.matches.add(match(4, 3, 100, 0));
    final rows = calculateStandings(tournament);
    expect(rows.map((r) => r.player.id), [1, 2, 3, 4]);
    expect(rows.first.seasonEligible, isTrue);
    expect(rows.last.seasonEligible, isFalse);
    expect(rows.first.ppm, 3);
    expect(rows.last.ppm, 3);
  });

  test('season final configured tie-break is win rate after equal PPM and differential', () {
    final tournament = competition(
      format: 'Season Tracker',
      win: '1',
      draw: '1',
      loss: '1',
    );
    for (var i = 0; i < 5; i++) {
      tournament.matches.addAll([match(1, 3, 1, 0), match(1, 3, 0, 1)]);
    }
    for (var i = 0; i < 10; i++) {
      tournament.matches.add(match(2, 4, 0, 0));
    }
    final rows = calculateStandings(tournament);
    expect(
      rows.indexWhere((r) => r.player.id == 1),
      lessThan(rows.indexWhere((r) => r.player.id == 2)),
    );
    expect(rows.first.ppm, 1);
    expect(rows.first.difference, 0);
  });

  test('scheduled and incomplete results never affect standings', () {
    final tournament = competition();
    tournament.matches.addAll([
      match(1, 2, 9, 0, status: 'scheduled'),
      const MatchPreview(
        home: '',
        away: '',
        homePlayerIds: [1],
        awayPlayerIds: [2],
      ),
      match(1, 2, 1, 1),
    ]);
    final rows = calculateStandings(tournament);
    final zed = rows.singleWhere((r) => r.player.id == 1);
    expect(zed.played, 1);
    expect(zed.draws, 1);
    expect(zed.points, 1);
    expect(zed.scored, 1);
    expect(zed.conceded, 1);
  });

  test('free play uses win rate while all totals stay available', () {
    final tournament = competition(format: 'Free Play');
    tournament.matches.addAll([match(1, 2, 2, 0), match(2, 3, 2, 0)]);
    final rows = calculateStandings(tournament);
    expect(rows.first.player.id, 1);
    expect(rows.first.winRate, 1);
    expect(rows.singleWhere((r) => r.player.id == 2).winRate, 0.5);
  });

  test('chess standings are left to the chess implementation', () {
    final tournament = CompetitionPreview(
      name: 'Chess',
      game: 'Chess',
      format: 'Swiss',
    );
    expect(calculateStandings(tournament), isEmpty);
  });
}
