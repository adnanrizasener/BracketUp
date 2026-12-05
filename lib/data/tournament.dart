import 'dart:convert';

import '../features/chess/domain/chess_settings.dart';

/// Tournament configuration shared by storage and the existing presentation.
class CompetitionPreview {
  CompetitionPreview({
    this.id,
    required this.name,
    required this.game,
    required this.format,
    this.teamSize = 1,
    List<String>? players,
    List<MatchPreview>? matches,
    this.finished = false,
    this.referenceData = false,
    this.winnerOnly = false,
    this.showStats = true,
    this.winPoints = '3',
    this.drawPoints = '1',
    this.lossPoints = '0',
    List<TournamentPlayer>? playerRecords,
    this.chessSettings,
    Map<String, int>? initialElo,
  }) : initialElo = Map.of(initialElo ?? const <String, int>{}),
       _players = List.of(players ?? <String>[]),
       playerRecords = List.of(playerRecords ?? <TournamentPlayer>[]),
       matches = matches ?? [];
  int? id;
  String name;
  final String game;
  final String format;
  final int teamSize;
  final List<String> _players;
  final List<TournamentPlayer> playerRecords;
  List<String> get players => playerRecords.isEmpty
      ? _players
      : playerRecords.map((player) => player.name).toList();
  void replacePlayers(List<TournamentPlayer> records) {
    _players.clear();
    playerRecords
      ..clear()
      ..addAll(records);
  }

  List<int> playerIds(List<String> names) => names
      .map(
        (name) => playerRecords.singleWhere((player) => player.name == name).id,
      )
      .toList();

  final List<MatchPreview> matches;
  bool finished;
  final bool referenceData;
  bool winnerOnly;
  bool showStats;
  String winPoints;
  String drawPoints;
  String lossPoints;
  Map<String, Object?> toMap() => {
    'name': name,
    'game': game,
    'format': format,
    'team_size': teamSize,
    'players': jsonEncode(players),
    'finished': finished ? 1 : 0,
    'winner_only': winnerOnly ? 1 : 0,
    'show_stats': showStats ? 1 : 0,
    'win_points': winPoints,
    'draw_points': drawPoints,
    'loss_points': lossPoints,
  };

  factory CompetitionPreview.fromMap(Map<String, Object?> row) =>
      CompetitionPreview(
        id: row['id'] as int,
        name: row['name'] as String,
        game: row['game'] as String,
        format: row['format'] as String,
        teamSize: row['team_size'] as int,
        players: (jsonDecode(row['players'] as String) as List).cast<String>(),
        finished: row['finished'] == 1,
        winnerOnly: row['winner_only'] == 1,
        showStats: row['show_stats'] == 1,
        winPoints: row['win_points'] as String,
        drawPoints: row['draw_points'] as String,
        lossPoints: row['loss_points'] as String,
      );

  /// Chess only: settings saved together with the tournament on creation.
  ChessSettings? chessSettings;

  /// Chess only: optional Elo per player name, saved on creation.
  final Map<String, int> initialElo;
  bool get chess => game == 'Chess';
  bool get freePlay => format == 'Free Play';
  bool get season => format == 'Season Tracker';
  String get summary => '$game • ${teamSize}v$teamSize • $format';
}

class MatchPreview {
  const MatchPreview({
    required this.home,
    required this.away,
    String result = '',
    this.id,
    this.homePlayerIds = const [],
    this.awayPlayerIds = const [],
    this.homeScore,
    this.awayScore,
    this.winnerSide,
    this.status = 'completed',
    this.roundNumber,
    this.fixtureSlot,
    this.date = '24 Oct 2026',
    this.homeClub = '',
    this.awayClub = '',
    // Preserve the public result argument used by existing reference fixtures.
    // ignore: prefer_initializing_formals
  }) : _result = result;
  final String home;
  final String away;
  final int? id;
  final List<int> homePlayerIds;
  final List<int> awayPlayerIds;
  final int? homeScore;
  final int? awayScore;
  final int? winnerSide;
  final String status;
  final int? roundNumber;
  final int? fixtureSlot;
  bool get fixture => roundNumber != null;
  final String _result;
  String get result => status == 'bye'
      ? 'Bye'
      : status != 'completed'
      ? 'Scheduled'
      : winnerSide != null
      ? 'Winner: ${winnerSide == 0 ? home : away}'
      : homeScore != null && awayScore != null
      ? '$homeScore–$awayScore'
      : _result;

  MatchPreview withId(int value) => MatchPreview(
    id: value,
    home: home,
    away: away,
    result: _result,
    date: date,
    homePlayerIds: homePlayerIds,
    awayPlayerIds: awayPlayerIds,
    homeScore: homeScore,
    awayScore: awayScore,
    winnerSide: winnerSide,
    status: status,
    roundNumber: roundNumber,
    fixtureSlot: fixtureSlot,
    homeClub: homeClub,
    awayClub: awayClub,
  );

  final String date;
  final String homeClub;
  final String awayClub;
}

class TournamentPlayer {
  const TournamentPlayer({
    required this.id,
    required this.tournamentId,
    required this.name,
    this.elo,
  });
  final int id;
  final int tournamentId;
  final String name;

  /// Optional chess rating (seeding only).
  final int? elo;
  factory TournamentPlayer.fromMap(Map<String, Object?> row) =>
      TournamentPlayer(
        id: row['id'] as int,
        tournamentId: row['tournament_id'] as int,
        name: row['name'] as String,
        elo: row['elo'] as int?,
      );
}
