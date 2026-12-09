import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../data/chess_integration.dart';
import '../../../data/tournament.dart';
import '../../../data/tournament_repository.dart';
import '../../chess/data/memory_chess_store.dart';
import '../../chess/data/sqlite_chess_store.dart';
import '../../chess/domain/swiss_engine.dart';
export '../../../data/tournament.dart';
export '../../../data/tournament_backup.dart';

class PreviewSession extends ChangeNotifier {
  PreviewSession({this.repository, ChessRoundStore? chessStore})
    : chessStore =
          chessStore ??
          (repository == null ? null : SqliteChessStore(repository.database));

  PreviewSession.demo() : repository = null, chessStore = MemoryChessStore() {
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
      _demoChess(-1, playedRounds: 3, totalRounds: 5),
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
      _demoChess(-2, playedRounds: 5, totalRounds: 5, finished: true),
    ]);
  }

  /// Demo chess tournaments are paired by the real Swiss engine and kept in
  /// the in-memory store; results follow a fixed, documented pattern.
  CompetitionPreview _demoChess(
    int id, {
    required int playedRounds,
    required int totalRounds,
    bool finished = false,
  }) {
    final records = [
      for (var i = 0; i < samplePlayers.length; i++)
        TournamentPlayer(id: i + 1, tournamentId: id, name: samplePlayers[i]),
    ];
    final settings = ChessSettings(rounds: totalRounds, drawSeed: 7);
    final store = chessStore! as MemoryChessStore;
    store.register(id, [
      for (final player in records)
        ChessPlayer(id: player.id, name: player.name),
    ], settings);
    const engine = SwissEngine();
    const pattern = [
      ChessOutcome.whiteWin,
      ChessOutcome.draw,
      ChessOutcome.blackWin,
    ];
    for (var round = 1; round <= playedRounds; round++) {
      // Both calls complete synchronously for the in-memory store.
      store.seedRound(id, engine, (board) => pattern[(round + board) % 3]);
    }
    if (finished) store.finish(id);
    return CompetitionPreview(
      id: id,
      name: 'Chess S1',
      game: 'Chess',
      format: 'Swiss',
      playerRecords: records,
      finished: finished,
      chessSettings: settings,
    );
  }

  final TournamentRepository? repository;

  /// Chess rounds, results and settings (SQLite, or in-memory for the demo).
  final ChessRoundStore? chessStore;
  int _demoIds = -100;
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
    if (repository != null) {
      await repository!.create(competition);
    } else if (competition.chess && chessStore is MemoryChessStore) {
      final id = _demoIds--;
      final records = [
        for (var i = 0; i < competition.players.length; i++)
          TournamentPlayer(
            id: i + 1,
            tournamentId: id,
            name: competition.players[i],
            elo: competition.initialElo[competition.players[i]],
          ),
      ];
      final settings =
          competition.chessSettings ??
          ChessSettings(rounds: ChessSettings.suggestedRounds(records.length));
      (chessStore! as MemoryChessStore).register(id, [
        for (final p in records)
          ChessPlayer(id: p.id, name: p.name, elo: p.elo),
      ], settings);
      competition
        ..id = id
        ..chessSettings = settings
        ..replacePlayers(records);
    }
    if (!_disposed) add(competition);
  }

  /// Backup file contents (pretty-printed JSON) of every saved competition.
  Future<String> exportBackup() async {
    final storage = repository;
    if (storage == null) throw StateError('Tournament storage is unavailable');
    return const JsonEncoder.withIndent('  ')
        .convert(await storage.exportBackup());
  }

  /// Indexes of backup competitions that already exist here; the user picks
  /// a [BackupConflictChoice] for each before [importBackup].
  List<int> backupConflicts(TournamentBackup backup) {
    final existing = {
      for (final competition in competitions)
        if (!competition.referenceData)
          tournamentIdentity(
            competition.name,
            competition.game,
            competition.format,
          ),
    };
    return [
      for (var i = 0; i < backup.tournaments.length; i++)
        if (existing.contains(backup.tournaments[i].identity)) i,
    ];
  }

  /// Imports in one transaction, then reloads the list. On failure nothing
  /// was changed.
  Future<BackupImportResult> importBackup(
    TournamentBackup backup,
    Map<int, BackupConflictChoice> choices,
  ) async {
    final storage = repository;
    if (storage == null) throw StateError('Tournament storage is unavailable');
    final result = await storage.importBackup(backup, choices);
    await load();
    return result;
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

  Future<void> addPlayer(
    CompetitionPreview competition,
    String name, {
    int? elo,
  }) async {
    if (competition.finished) throw StateError('Tournament is completed');
    if (repository == null &&
        competition.chess &&
        competition.id != null &&
        chessStore is MemoryChessStore) {
      final records = competition.playerRecords;
      final player = TournamentPlayer(
        id: records.fold(0, (max, p) => p.id > max ? p.id : max) + 1,
        tournamentId: competition.id!,
        name: name.trim(),
        elo: elo,
      );
      (chessStore! as MemoryChessStore).addPlayer(
        competition.id!,
        ChessPlayer(id: player.id, name: player.name, elo: elo),
      );
      competition.replacePlayers([...records, player]);
    } else if (repository == null) {
      if (!competition.players.any(
        (p) => p.toLowerCase() == name.trim().toLowerCase(),
      )) {
        competition.players.add(name.trim());
      }
    } else {
      final player = competition.chess
          ? await repository!.addChessPlayer(competition.id!, name, elo)
          : await repository!.addPlayer(competition.id!, name);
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
      if (repository != null) {
        await repository!.update(competition);
      } else if (competition.chess &&
          competition.finished &&
          !oldFinished &&
          competition.id != null &&
          chessStore is MemoryChessStore) {
        (chessStore! as MemoryChessStore).finish(competition.id!);
      }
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
