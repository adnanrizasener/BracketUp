import 'package:flutter/foundation.dart';

import '../../../data/chess_integration.dart';
import '../domain/chess_standings_service.dart';
import '../domain/swiss_engine.dart';

/// Application service for one chess tournament: UI -> service -> engine ->
/// store. Widgets never pair players or compute standings themselves.
class ChessController extends ChangeNotifier {
  ChessController({
    required this.store,
    required this.tournamentId,
    this.engine = const SwissEngine(),
  });
  final ChessRoundStore store;
  final int tournamentId;
  final SwissEngine engine;

  ChessTournamentInput? _state;
  List<ChessStanding> _standings = const [];
  bool loading = false;
  bool busy = false;
  String? loadError;

  /// Explanations from the last generated round (e.g. a repeated bye).
  List<String> lastNotes = const [];
  bool _disposed = false;

  ChessTournamentInput? get state => _state;
  List<ChessStanding> get standings => _standings;
  bool get ready => _state != null;
  bool get finished => _state?.finished ?? false;
  int get totalRounds => _state?.settings.rounds ?? 0;
  int get generatedRounds => _state?.rounds.length ?? 0;
  ChessRoundData? get currentRound =>
      (_state?.rounds.isEmpty ?? true) ? null : _state!.rounds.last;
  int get completedGames => _state == null
      ? 0
      : _state!.rounds.expand((r) => r.games).where((b) => b.complete).length;
  int get pendingGames => _state == null
      ? 0
      : _state!.rounds.expand((r) => r.games).where((b) => !b.complete).length;
  bool get allRoundsPlayed =>
      _state != null &&
      generatedRounds >= totalRounds &&
      (currentRound?.complete ?? false);

  /// Why "Generate Next Round" is unavailable, or null when it can be used.
  String? get generateBlocker {
    final state = _state;
    if (state == null) return 'Chess data is loading.';
    if (state.finished) return 'This tournament is completed.';
    if (state.players.length < ChessSettings.minPlayers) {
      return 'Add at least ${ChessSettings.minPlayers} players.';
    }
    final round = currentRound;
    if (round != null && !round.complete) {
      return 'Enter every result of round ${round.number} first (${round.pendingGames} pending).';
    }
    if (generatedRounds >= totalRounds) {
      return 'All $totalRounds rounds have been played.';
    }
    return null;
  }

  String playerName(int id) => _state?.player(id)?.name ?? 'Unknown player';
  ChessPlayer? player(int id) => _state?.player(id);
  ChessStanding? standingOf(int id) =>
      _standings.where((row) => row.player.id == id).firstOrNull;

  Future<void> load() async {
    loading = true;
    loadError = null;
    _notify();
    try {
      _apply(await store.load(tournamentId));
    } catch (error) {
      loadError = error is ChessStoreException
          ? error.message
          : 'Could not load chess data. Please try again.';
    } finally {
      loading = false;
      _notify();
    }
  }

  void _apply(ChessTournamentInput state) {
    _state = state;
    _standings = ChessStandingsService.calculate(state);
  }

  /// Runs a write and always reloads afterwards so the screen shows exactly
  /// what is stored. Returns an error message, or null on success.
  Future<String?> _write(
    Future<void> Function(ChessTournamentInput) action,
  ) async {
    if (busy) return 'Please wait for the current action to finish.';
    busy = true;
    _notify();
    String? error;
    try {
      // Acts on the state the organiser is looking at. If anything changed
      // since, the store rejects the write (expectedRevision) and we reload.
      final state = _state ?? await store.load(tournamentId);
      await action(state);
    } on ChessStoreException catch (e) {
      error = e.message;
    } on _EngineFailure catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Could not save chess data. Please try again.';
    }
    try {
      _apply(await store.load(tournamentId));
    } catch (_) {
      error ??= 'Could not reload chess data. Please try again.';
    }
    busy = false;
    _notify();
    return error;
  }

  Future<String?> generateNextRound() => _write((state) async {
    final result = engine.generateNextRound(state);
    if (!result.success) throw _EngineFailure(result.failure!.message);
    await store.saveRound(
      tournamentId,
      result.round!,
      expectedRevision: state.revision,
    );
    lastNotes = result.notes;
  });

  Future<String?> saveResults(
    int roundNumber,
    Map<int, ChessOutcome?> results,
  ) => _write(
    (state) => store.saveResults(
      tournamentId,
      roundNumber,
      results,
      expectedRevision: state.revision,
    ),
  );

  Future<String?> saveSettings(ChessSettings settings) => _write(
    (state) => store.saveSettings(
      tournamentId,
      settings,
      expectedRevision: state.revision,
    ),
  );

  Future<String?> setElo(int playerId, int? elo) => _write(
    (state) => store.setElo(
      tournamentId,
      playerId,
      elo,
      expectedRevision: state.revision,
    ),
  );

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _EngineFailure implements Exception {
  const _EngineFailure(this.message);
  final String message;
}
