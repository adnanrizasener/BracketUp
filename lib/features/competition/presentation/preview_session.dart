import 'package:flutter/foundation.dart';

import '../../../data/tournament.dart';
import '../../../data/tournament_repository.dart';
export '../../../data/tournament.dart';

class PreviewSession extends ChangeNotifier {
  PreviewSession({this.repository});

  PreviewSession.demo() : repository = null {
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

  final TournamentRepository? repository;
  bool loading = false;
  String? loadError;
  bool _disposed = false;

  Future<void> load() async {
    if (repository == null || loading) return;
    loading = true;
    loadError = null;
    notifyListeners();
    try {
      final saved = await repository!.readAll();
      if (!_disposed) {
        competitions
          ..clear()
          ..addAll(saved);
      }
    } catch (_) {
      loadError = 'Could not load competitions. Please try again.';
    } finally {
      loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> create(CompetitionPreview competition) async {
    if (repository != null) await repository!.create(competition);
    if (!_disposed) add(competition);
  }

  Future<void> deleteCompetition(int id) =>
      _deleteCompetition(id, archived: false);

  Future<void> deleteArchivedCompetition(int id) =>
      _deleteCompetition(id, archived: true);

  Future<void> _deleteCompetition(int id, {required bool archived}) async {
    final storage = repository;
    if (storage == null) throw StateError('Tournament storage is unavailable');
    if (archived) {
      await storage.deleteArchived(id);
    } else {
      await storage.delete(id, activeOnly: true);
    }
    competitions.removeWhere((competition) => competition.id == id);
    if (!_disposed) notifyListeners();
  }

  Future<void> addPlayer(CompetitionPreview competition, String name) async {
    if (competition.finished) throw StateError('Tournament is completed');
    if (repository == null) {
      if (!competition.players.any(
        (p) => p.toLowerCase() == name.trim().toLowerCase(),
      )) {
        competition.players.add(name.trim());
      }
    } else {
      final player = await repository!.addPlayer(competition.id!, name);
      competition.replacePlayers([...competition.playerRecords, player]);
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> saveMatch(
    CompetitionPreview competition,
    MatchPreview match, {
    MatchPreview? previous,
  }) async {
    if (competition.finished) throw StateError('Tournament is completed');
    final saved = repository == null
        ? match
        : await repository!.saveMatch(competition.id!, match);
    final original =
        previous ??
        (match.id == null
            ? null
            : competition.matches.where((m) => m.id == match.id).firstOrNull);
    if (original == null) {
      competition.matches.insert(0, saved);
    } else {
      final index = competition.matches.indexWhere(
        (item) => original.id != null
            ? item.id == original.id
            : identical(item, original),
      );
      if (index >= 0) competition.matches[index] = saved;
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> manageFixtures(
    CompetitionPreview competition, {
    bool advance = false,
  }) async {
    if (competition.finished) throw StateError('Tournament is completed');
    if (repository == null || competition.id == null) {
      throw StateError('Fixture generation requires a saved tournament.');
    }
    if (advance) {
      await repository!.advanceKnockout(competition.id!);
    } else {
      await repository!.generateFixtures(competition.id!);
    }
    competition.matches
      ..clear()
      ..addAll(await repository!.loadHistory(competition.id!));
    if (!_disposed) notifyListeners();
  }

  Future<void> deleteMatch(
    CompetitionPreview competition,
    MatchPreview match,
  ) async {
    if (competition.finished) throw StateError('Tournament is completed');
    if (repository != null) {
      await repository!.deleteMatch(competition.id!, match.id!);
    }
    competition.matches.removeWhere(
      (item) => match.id != null ? item.id == match.id : identical(item, match),
    );
    if (!_disposed) notifyListeners();
  }

  Future<void> updateDetails(
    CompetitionPreview competition, {
    String? name,
    bool? finished,
    bool? winnerOnly,
    bool? showStats,
    String? winPoints,
    String? drawPoints,
    String? lossPoints,
  }) async {
    if (competition.finished) throw StateError('Tournament is completed');
    final oldRules = (
      competition.winnerOnly,
      competition.showStats,
      competition.winPoints,
      competition.drawPoints,
      competition.lossPoints,
    );
    final oldName = competition.name;
    final oldFinished = competition.finished;
    competition.name = name ?? oldName;
    competition.finished = finished ?? oldFinished;
    competition.winnerOnly = winnerOnly ?? competition.winnerOnly;
    competition.showStats = showStats ?? competition.showStats;
    competition.winPoints = winPoints ?? competition.winPoints;
    competition.drawPoints = drawPoints ?? competition.drawPoints;
    competition.lossPoints = lossPoints ?? competition.lossPoints;
    try {
      if (repository != null) await repository!.update(competition);
    } catch (_) {
      competition.winnerOnly = oldRules.$1;
      competition.showStats = oldRules.$2;
      competition.winPoints = oldRules.$3;
      competition.drawPoints = oldRules.$4;
      competition.lossPoints = oldRules.$5;
      competition.name = oldName;
      competition.finished = oldFinished;
      rethrow;
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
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
