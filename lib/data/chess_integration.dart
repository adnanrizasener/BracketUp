import '../features/chess/domain/chess_settings.dart';

export '../features/chess/domain/chess_settings.dart';

/// Shared chess data contract between the Swiss engine, storage and screens.
/// IDs reference the application's persisted tournament and player IDs.

/// A null outcome means "not played yet" and is never treated as a draw.
enum ChessOutcome { whiteWin, draw, blackWin, bye }

extension ChessOutcomeLabel on ChessOutcome {
  String get label => switch (this) {
    ChessOutcome.whiteWin => '1–0',
    ChessOutcome.draw => '½–½',
    ChessOutcome.blackWin => '0–1',
    ChessOutcome.bye => 'Bye',
  };

  /// Storage code; byes are stored in their own table.
  String get code => switch (this) {
    ChessOutcome.whiteWin => '1-0',
    ChessOutcome.draw => '1/2-1/2',
    ChessOutcome.blackWin => '0-1',
    ChessOutcome.bye => 'bye',
  };

  static ChessOutcome? parse(String? code) {
    for (final outcome in ChessOutcome.values) {
      if (outcome.code == code) return outcome;
    }
    return null;
  }
}

class ChessPlayer {
  const ChessPlayer({required this.id, required this.name, this.elo});
  final int id;
  final String name;

  /// Optional rating, used only for the starting order (no rating updates).
  final int? elo;
}

/// A board. A bye has no black player and the explicit [ChessOutcome.bye].
class ChessBoardData {
  const ChessBoardData({
    required this.board,
    required this.whitePlayerId,
    this.blackPlayerId,
    this.outcome,
  });
  final int board;
  final int whitePlayerId;
  final int? blackPlayerId;
  final ChessOutcome? outcome;
  bool get isBye => blackPlayerId == null;
  bool get complete => outcome != null;
  List<int> get playerIds => [whitePlayerId, ?blackPlayerId];

  ChessBoardData withOutcome(ChessOutcome? value) => ChessBoardData(
    board: board,
    whitePlayerId: whitePlayerId,
    blackPlayerId: blackPlayerId,
    outcome: value,
  );
}

class ChessRoundData {
  const ChessRoundData({required this.number, required this.boards});
  final int number;
  final List<ChessBoardData> boards;
  Iterable<ChessBoardData> get games => boards.where((b) => !b.isBye);
  ChessBoardData? get bye => boards.where((b) => b.isBye).firstOrNull;
  bool get complete => boards.every((board) => board.complete);
  int get pendingGames => games.where((board) => !board.complete).length;
}

/// Everything the engine and screens need about one saved chess tournament.
class ChessTournamentInput {
  const ChessTournamentInput({
    required this.tournamentId,
    required this.players,
    required this.rounds,
    required this.settings,
    required this.revision,
    this.finished = false,
  });
  final int tournamentId;
  final List<ChessPlayer> players;
  final List<ChessRoundData> rounds;
  final ChessSettings settings;

  /// Incremented by every chess write; stale writes are rejected.
  final int revision;
  final bool finished;
  List<int> get playerIds => [for (final player in players) player.id];
  ChessPlayer? player(int id) =>
      players.where((player) => player.id == id).firstOrNull;
}

/// Rejected chess write. [message] is safe to show to the organiser.
class ChessStoreException implements Exception {
  const ChessStoreException(this.message, {this.conflict = false});
  final String message;

  /// True when another write happened first (expectedRevision mismatch).
  final bool conflict;
  @override
  String toString() => message;
}

/// Persistence port. Implementations validate shape, IDs and revision and
/// write each operation atomically.
abstract interface class ChessRoundStore {
  Future<ChessTournamentInput> load(int tournamentId);
  Future<void> saveRound(
    int tournamentId,
    ChessRoundData round, {
    required int expectedRevision,
  });

  /// Board number -> outcome (null clears a result of the latest round).
  Future<void> saveResults(
    int tournamentId,
    int roundNumber,
    Map<int, ChessOutcome?> results, {
    required int expectedRevision,
  });
  Future<void> saveSettings(
    int tournamentId,
    ChessSettings settings, {
    required int expectedRevision,
  });
  Future<void> setElo(
    int tournamentId,
    int playerId,
    int? elo, {
    required int expectedRevision,
  });
}
