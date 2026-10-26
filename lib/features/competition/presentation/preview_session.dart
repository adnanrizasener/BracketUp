import 'package:flutter/foundation.dart';

/// Presentation data for exploring the frontend without a database or engines.
class CompetitionPreview {
  CompetitionPreview({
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
  }) : players = players ?? [],
       matches = matches ?? [];
  String name;
  final String game;
  final String format;
  final int teamSize;
  final List<String> players;
  final List<MatchPreview> matches;
  bool finished;
  final bool referenceData;
  final bool winnerOnly;
  final bool showStats;
  final String winPoints;
  final String drawPoints;
  final String lossPoints;
  bool get chess => game == 'Chess';
  bool get freePlay => format == 'Free Play';
  bool get season => format == 'Season Tracker';
  String get summary => '$game • ${teamSize}v$teamSize • $format';
}

class MatchPreview {
  const MatchPreview({
    required this.home,
    required this.away,
    required this.result,
    this.date = '24 Oct 2026',
    this.homeClub = '',
    this.awayClub = '',
  });
  final String home;
  final String away;
  final String result;
  final String date;
  final String homeClub;
  final String awayClub;
}

class PreviewSession extends ChangeNotifier {
  PreviewSession() {
    competitions.addAll([
      CompetitionPreview(
        name: 'PS Cafe League',
        game: 'Football',
        format: 'Season Tracker',
        teamSize: 2,
        players: [...samplePlayers],
        matches: [...footballMatches],
        referenceData: true,
      ),
      CompetitionPreview(
        name: 'Friday Billiards',
        game: 'Custom Game',
        format: 'Free Play',
        players: ['Ahmet', 'Mehmet', 'Veli', 'Osman'],
        referenceData: true,
        matches: [
          const MatchPreview(home: 'Ahmet', away: 'Mehmet', result: '5–3'),
          const MatchPreview(home: 'Veli', away: 'Osman', result: '2–5'),
        ],
      ),
      CompetitionPreview(
        name: 'Chess S1',
        game: 'Chess',
        format: 'Swiss',
        players: [...samplePlayers],
        referenceData: true,
      ),
      CompetitionPreview(
        name: 'NBA Blacktop S1',
        game: 'Basketball',
        format: 'Season Tracker',
        players: [...samplePlayers],
        referenceData: true,
        finished: true,
        matches: [
          const MatchPreview(home: 'Ahmet', away: 'Mehmet', result: '83–79'),
        ],
      ),
      CompetitionPreview(
        name: 'Chess S1',
        game: 'Chess',
        format: 'Swiss',
        players: [...samplePlayers],
        referenceData: true,
        finished: true,
      ),
    ]);
  }

  static const samplePlayers = [
    'Ahmet',
    'Mehmet',
    'Veli',
    'İhsan',
    'Efe',
    'Osman',
  ];
  static const footballMatches = [
    MatchPreview(
      home: 'Ahmet + Mehmet',
      away: 'Veli + İhsan',
      result: '5–3',
      date: '22 Oct 2026',
    ),
    MatchPreview(
      home: 'Mehmet + Osman',
      away: 'Ahmet + Efe',
      result: '2–2',
      date: '20 Oct 2026',
    ),
    MatchPreview(
      home: 'Veli + Osman',
      away: 'Efe + İhsan',
      result: '1–4',
      date: '18 Oct 2026',
    ),
  ];
  final List<CompetitionPreview> competitions = [];
  void refresh() => notifyListeners();
  void add(CompetitionPreview competition) {
    competitions.add(competition);
    notifyListeners();
  }
}
