/// Integration contract only. No pairing, ranking, or chess scoring algorithms.
/// IDs reference the application's persisted tournament and player IDs.
class ChessTournamentInput {
  const ChessTournamentInput({
    required this.tournamentId,
    required this.playerIds,
    required this.rounds,
    required this.rules,
    required this.revision,
  });
  final int tournamentId;
  final List<int> playerIds;
  final List<ChessRoundData> rounds;
  final Map<String, String> rules;
  final int revision;
}

enum ChessOutcome { whiteWin, draw, blackWin, bye }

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
}

class ChessRoundData {
  const ChessRoundData({required this.number, required this.boards});
  final int number;
  final List<ChessBoardData> boards;
}

class ChessRankingData {
  const ChessRankingData({
    required this.playerId,
    required this.rank,
    required this.points,
    required this.tieBreaks,
  });
  final int playerId;
  final int rank;
  final String points;
  final Map<String, String> tieBreaks;
}

/// Supplied by the teammate's engine. The UI never guesses pairings or rankings.
abstract interface class ChessEngineAdapter {
  Future<ChessRoundData> pairNextRound(ChessTournamentInput input);
  Future<List<ChessRankingData>> rank(ChessTournamentInput input);
}

/// Future SQLite adapter must enforce the validation and atomicity rules in
/// docs/chess-integration.md. No implementation is registered until integration.
abstract interface class ChessRoundStore {
  Future<ChessTournamentInput> load(int tournamentId);
  Future<void> saveRound(
    int tournamentId,
    ChessRoundData round, {
    required int expectedRevision,
  });
}
