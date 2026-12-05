import '../../../data/chess_integration.dart';
import '../domain/chess_round_validation.dart';
import '../domain/swiss_engine.dart';
import 'sqlite_chess_store.dart';

/// Non-persistent [ChessRoundStore] for the reference/demo session and widget
/// tests. It applies exactly the same validation and revision rules as the
/// SQLite store; only the storage medium differs.
class MemoryChessStore implements ChessRoundStore {
  final Map<int, ChessTournamentInput> _states = {};

  void register(
    int tournamentId,
    List<ChessPlayer> players,
    ChessSettings settings,
  ) {
    final errors = settings.validate(players.length);
    if (errors.isNotEmpty) throw ArgumentError(errors.first);
    _states[tournamentId] = ChessTournamentInput(
      tournamentId: tournamentId,
      players: List.unmodifiable(players),
      rounds: const [],
      settings: settings,
      revision: 0,
    );
  }

  bool contains(int tournamentId) => _states.containsKey(tournamentId);

  /// Demo data only: pairs the next round with the real [engine] and records
  /// the given outcomes, synchronously.
  void seedRound(
    int tournamentId,
    SwissEngine engine,
    ChessOutcome Function(int board) outcome,
  ) {
    final state = _state(tournamentId);
    final result = engine.generateNextRound(state);
    if (!result.success) throw StateError(result.failure!.message);
    final round = result.round!;
    final error = ChessRoundValidation.newRound(state, round);
    if (error != null) throw StateError(error);
    _replace(
      state,
      rounds: [
        ...state.rounds,
        ChessRoundData(
          number: round.number,
          boards: [
            for (final board in round.boards)
              board.isBye ? board : board.withOutcome(outcome(board.board)),
          ],
        ),
      ],
    );
  }

  void addPlayer(int tournamentId, ChessPlayer player) {
    final state = _state(tournamentId);
    if (state.finished) {
      throw const ChessStoreException('This tournament is completed.');
    }
    if (state.rounds.isNotEmpty) {
      throw const ChessStoreException(
        'The roster is locked after the first chess round.',
      );
    }
    final error = ChessSettings.validateElo(player.elo);
    if (error != null) throw ChessStoreException(error);
    _replace(state, players: [...state.players, player]);
  }

  /// Marks the tournament completed (archived, read-only).
  void finish(int tournamentId) {
    final state = _state(tournamentId);
    if (state.rounds.any((round) => !round.complete)) {
      throw const ChessStoreException(
        'Enter every result of the current round before finishing.',
      );
    }
    _replace(state, finished: true);
  }

  ChessTournamentInput _state(int tournamentId) {
    final state = _states[tournamentId];
    if (state == null) {
      throw const ChessStoreException('Chess tournament no longer exists.');
    }
    return state;
  }

  ChessTournamentInput _checked(int tournamentId, int expectedRevision) {
    final state = _state(tournamentId);
    if (state.finished) {
      throw const ChessStoreException(
        'This tournament is completed. Results are read-only.',
      );
    }
    if (state.revision != expectedRevision) {
      throw const ChessStoreException(
        'The tournament changed since it was opened. The latest data has been reloaded.',
        conflict: true,
      );
    }
    return state;
  }

  void _replace(
    ChessTournamentInput state, {
    List<ChessPlayer>? players,
    List<ChessRoundData>? rounds,
    ChessSettings? settings,
    bool? finished,
  }) {
    _states[state.tournamentId] = ChessTournamentInput(
      tournamentId: state.tournamentId,
      players: List.unmodifiable(players ?? state.players),
      rounds: List.unmodifiable(rounds ?? state.rounds),
      settings: settings ?? state.settings,
      revision: state.revision + 1,
      finished: finished ?? state.finished,
    );
  }

  @override
  Future<ChessTournamentInput> load(int tournamentId) async =>
      _state(tournamentId);

  @override
  Future<void> saveRound(
    int tournamentId,
    ChessRoundData round, {
    required int expectedRevision,
  }) async {
    final state = _checked(tournamentId, expectedRevision);
    final error = ChessRoundValidation.newRound(state, round);
    if (error != null) throw ChessStoreException(error);
    _replace(state, rounds: [...state.rounds, round]);
  }

  @override
  Future<void> saveResults(
    int tournamentId,
    int roundNumber,
    Map<int, ChessOutcome?> results, {
    required int expectedRevision,
  }) async {
    final state = _checked(tournamentId, expectedRevision);
    final error = ChessRoundValidation.results(state, roundNumber, results);
    if (error != null) throw ChessStoreException(error);
    _replace(
      state,
      rounds: [
        for (final round in state.rounds)
          round.number != roundNumber
              ? round
              : ChessRoundData(
                  number: round.number,
                  boards: [
                    for (final board in round.boards)
                      results.containsKey(board.board)
                          ? board.withOutcome(results[board.board])
                          : board,
                  ],
                ),
      ],
    );
  }

  @override
  Future<void> saveSettings(
    int tournamentId,
    ChessSettings settings, {
    required int expectedRevision,
  }) async {
    final state = _checked(tournamentId, expectedRevision);
    final error = SqliteChessStore.settingsChangeError(state, settings);
    if (error != null) throw ChessStoreException(error);
    _replace(state, settings: settings);
  }

  @override
  Future<void> setElo(
    int tournamentId,
    int playerId,
    int? elo, {
    required int expectedRevision,
  }) async {
    final state = _checked(tournamentId, expectedRevision);
    final error = SqliteChessStore.eloChangeError(state, elo);
    if (error != null) throw ChessStoreException(error);
    if (state.player(playerId) == null) {
      throw const ChessStoreException('Player no longer exists.');
    }
    _replace(
      state,
      players: [
        for (final player in state.players)
          player.id == playerId
              ? ChessPlayer(id: player.id, name: player.name, elo: elo)
              : player,
      ],
    );
  }
}
