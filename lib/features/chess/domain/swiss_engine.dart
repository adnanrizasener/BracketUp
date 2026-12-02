import '../../../data/chess_integration.dart';
import 'chess_color_service.dart';
import 'chess_elo_service.dart';
import 'chess_round_validation.dart';
import 'chess_standings_service.dart';

enum ChessPairingError {
  tournamentFinished,
  invalidPlayerCount,
  invalidSettings,
  invalidHistory,
  previousRoundIncomplete,
  roundLimitReached,
  noValidPairing,
}

class ChessPairingFailure {
  const ChessPairingFailure(this.code, this.message);
  final ChessPairingError code;

  /// Explanation for the organiser; no rule is ever broken silently.
  final String message;
  @override
  String toString() => '${code.name}: $message';
}

class ChessPairingResult {
  const ChessPairingResult.success(
    ChessRoundData this.round, {
    this.notes = const [],
  }) : failure = null;
  const ChessPairingResult.failure(ChessPairingFailure this.failure)
    : round = null,
      notes = const [];
  final ChessRoundData? round;
  final ChessPairingFailure? failure;

  /// Explanations of compromises, e.g. why a player receives a second bye.
  final List<String> notes;
  bool get success => round != null;
}

class _SearchLimit implements Exception {}

/// Simplified Swiss pairing. Pure Dart: no Flutter, no storage.
///
/// 1. Validate players (2-32), settings, history and the round limit.
///    The previous round must be complete.
/// 2. Rank players by points, then by starting rank (Elo or seeded draw).
/// 3. Odd field: try bye candidates in order (fewest byes, lowest points,
///    lowest rank) and keep the first one for which the rest can be paired.
/// 4. Pair with depth-first backtracking: the highest-ranked unpaired player
///    takes the best legal opponent first (closest points, smallest colour
///    clash, then the "top half vs bottom half" partner inside the score
///    group). Rematches are never generated. Failed sub-sets are memoised
///    and the search has a node budget, so it cannot hang.
/// 5. Colours are assigned per board from the colour histories.
class SwissEngine {
  const SwissEngine({this.searchBudget = 200000});

  /// Maximum DFS nodes for one round (all bye candidates together).
  final int searchBudget;

  ChessPairingResult generateNextRound(ChessTournamentInput input) {
    ChessPairingResult fail(ChessPairingError code, String message) =>
        ChessPairingResult.failure(ChessPairingFailure(code, message));

    if (input.finished) {
      return fail(
        ChessPairingError.tournamentFinished,
        'This tournament is completed. No more rounds can be generated.',
      );
    }
    final count = input.players.length;
    if (count < ChessSettings.minPlayers || count > ChessSettings.maxPlayers) {
      return fail(
        ChessPairingError.invalidPlayerCount,
        'Chess tournaments need ${ChessSettings.minPlayers}-${ChessSettings.maxPlayers} players. This one has $count.',
      );
    }
    final historyError = ChessRoundValidation.history(
      input.playerIds,
      input.rounds,
    );
    if (historyError != null) {
      return fail(ChessPairingError.invalidHistory, historyError);
    }
    if (input.rounds.any((round) => !round.complete)) {
      final round = input.rounds.lastWhere((round) => !round.complete);
      return fail(
        ChessPairingError.previousRoundIncomplete,
        'Round ${round.number} still has ${round.pendingGames} game(s) without a result. Enter every result first.',
      );
    }
    if (input.rounds.length >= input.settings.rounds) {
      return fail(
        ChessPairingError.roundLimitReached,
        'All ${input.settings.rounds} rounds have been played. Finish the tournament to see the final standings.',
      );
    }
    final settingsErrors = input.settings.validate(
      count,
      playedRounds: input.rounds.length,
    );
    if (settingsErrors.isNotEmpty) {
      return fail(ChessPairingError.invalidSettings, settingsErrors.first);
    }

    final points = ChessStandingsService.pointsHalf(
      input.playerIds,
      input.rounds,
    );
    final start = ChessEloService.startingOrder(input.players, input.settings);
    final startIndex = {for (var i = 0; i < start.length; i++) start[i].id: i};
    final ranked = [...input.playerIds]
      ..sort((a, b) {
        final order = points[b]!.compareTo(points[a]!);
        return order != 0 ? order : startIndex[a]!.compareTo(startIndex[b]!);
      });
    final met = <(int, int)>{};
    final byes = {for (final id in input.playerIds) id: 0};
    for (final round in input.rounds) {
      for (final board in round.boards) {
        if (board.isBye) {
          byes[board.whitePlayerId] = byes[board.whitePlayerId]! + 1;
        } else {
          met.add(_key(board.whitePlayerId, board.blackPlayerId!));
        }
      }
    }
    final colors = ChessColorService.histories(input.playerIds, input.rounds);
    final number = input.rounds.length + 1;
    final search = _Search(
      points: points,
      met: met,
      colors: colors,
      budget: searchBudget,
      lookahead: number < input.settings.rounds,
      allPlayers: ranked,
    );

    try {
      if (count.isEven) {
        final pairs =
            search.pair(ranked, safeOnly: true) ??
            search.pair(ranked, safeOnly: false);
        if (pairs != null) {
          return ChessPairingResult.success(
            _round(number, pairs, null, points, ranked, colors),
          );
        }
      } else {
        final rankIndex = {
          for (var i = 0; i < ranked.length; i++) ranked[i]: i,
        };
        final candidates = [...ranked]
          ..sort((a, b) {
            var order = byes[a]!.compareTo(byes[b]!);
            if (order == 0) order = points[a]!.compareTo(points[b]!);
            if (order == 0) order = rankIndex[b]!.compareTo(rankIndex[a]!);
            return order;
          });
        // Fewest previous byes first. Within that tier, a pairing that keeps
        // the next round pairable is preferred over one that does not.
        final tiers = <int, List<int>>{};
        for (final id in candidates) {
          tiers.putIfAbsent(byes[id]!, () => []).add(id);
        }
        final attempts = [
          for (final tier in (tiers.keys.toList()..sort()))
            for (final safe in [true, false])
              for (final bye in tiers[tier]!) (bye, safe),
        ];
        for (final (bye, safe) in attempts) {
          final pairs = search.pair([...ranked]..remove(bye), safeOnly: safe);
          if (pairs == null) continue;
          final notes = <String>[
            if (byes[bye]! > 0)
              '${input.player(bye)!.name} receives another bye: every player without a bye would otherwise face a repeat opponent.',
          ];
          return ChessPairingResult.success(
            _round(number, pairs, bye, points, ranked, colors),
            notes: notes,
          );
        }
      }
    } on _SearchLimit {
      return fail(
        ChessPairingError.noValidPairing,
        'No valid pairing was found within the search limit for round $number. Reduce the number of rounds or review the participants.',
      );
    }
    return fail(
      ChessPairingError.noValidPairing,
      'Round $number cannot be paired without a repeat game. Reduce the number of rounds or review the participants.',
    );
  }

  ChessRoundData _round(
    int number,
    List<(int, int)> pairs,
    int? bye,
    Map<int, int> points,
    List<int> ranked,
    Map<int, ChessColorHistory> colors,
  ) {
    final rank = {for (var i = 0; i < ranked.length; i++) ranked[i]: i};
    // Pairs are (higher, lower). Top boards: most points, then best rank.
    final ordered = [...pairs]
      ..sort((a, b) {
        int best((int, int) p) =>
            points[p.$1]! > points[p.$2]! ? points[p.$1]! : points[p.$2]!;
        final order = best(b).compareTo(best(a));
        return order != 0 ? order : rank[a.$1]!.compareTo(rank[b.$1]!);
      });
    final boards = <ChessBoardData>[];
    for (var i = 0; i < ordered.length; i++) {
      final (higher, lower) = ordered[i];
      final whiteIsHigher = ChessColorService.higherGetsWhite(
        colors[higher]!,
        colors[lower]!,
        i + 1,
      );
      boards.add(
        ChessBoardData(
          board: i + 1,
          whitePlayerId: whiteIsHigher ? higher : lower,
          blackPlayerId: whiteIsHigher ? lower : higher,
        ),
      );
    }
    if (bye != null) {
      boards.add(
        ChessBoardData(
          board: boards.length + 1,
          whitePlayerId: bye,
          outcome: ChessOutcome.bye,
        ),
      );
    }
    return ChessRoundData(number: number, boards: boards);
  }

  static (int, int) _key(int a, int b) => a < b ? (a, b) : (b, a);
}

class _Search {
  _Search({
    required this.points,
    required this.met,
    required this.colors,
    required this.budget,
    required this.lookahead,
    required this.allPlayers,
  });
  final Map<int, int> points;
  final Set<(int, int)> met;
  final Map<int, ChessColorHistory> colors;
  final int budget;

  /// When true (more rounds follow), a pairing that would leave the next round
  /// impossible to pair is avoided if another pairing exists.
  final bool lookahead;
  final List<int> allPlayers;
  int _nodes = 0;

  /// Nodes per lookahead attempt, and for all lookahead work in one round.
  /// When spent, the engine simply falls back to the plain search.
  static const lookaheadBudget = 4000;
  static const lookaheadTotal = 120000;
  int _lookaheadLeft = lookaheadTotal;

  int get _lookaheadSlice =>
      _lookaheadLeft < lookaheadBudget ? _lookaheadLeft : lookaheadBudget;

  /// [players] sorted best first. Returns (higher, lower) pairs or null.
  /// [safeOnly]: only accept pairings that keep the next round pairable.
  List<(int, int)>? pair(List<int> players, {required bool safeOnly}) {
    final n = players.length;
    if (n == 0) return safeOnly && !_nextRoundPairable(const []) ? null : [];
    final candidates = _preferences(players);
    if (safeOnly) {
      if (!lookahead || _lookaheadLeft <= 0) return null;
      final result = matchPreferences(
        candidates,
        budget: _lookaheadSlice,
        accept: (pairs) => _nextRoundPairable([
          for (final p in pairs) (players[p.$1], players[p.$2]),
        ]),
      );
      _lookaheadLeft -= result.nodes;
      return result.pairs?.map((p) => (players[p.$1], players[p.$2])).toList();
    }
    final result = matchPreferences(candidates, budget: budget - _nodes);
    _nodes += result.nodes;
    if (result.limitReached) throw _SearchLimit();
    return result.pairs?.map((p) => (players[p.$1], players[p.$2])).toList();
  }

  /// Preference list per player: closest points (absolute colour clashes
  /// count as half a point), smallest colour clash, the
  /// opposite half of the score group ("top half vs bottom half"), then the
  /// fold partner (position + half the group size), then rank.
  List<List<int>> _preferences(List<int> players) {
    final n = players.length;
    final groupPosition = <int, int>{};
    final groupSize = <int, int>{};
    for (final id in players) {
      final group = points[id]!;
      groupPosition[id] = groupSize[group] ?? 0;
      groupSize[group] = (groupSize[group] ?? 0) + 1;
    }
    bool topHalf(int id) => groupPosition[id]! < groupSize[points[id]!]! ~/ 2;
    return List.generate(n, (i) {
      final a = players[i];
      final options = [
        for (var j = i + 1; j < n; j++)
          if (!met.contains(SwissEngine._key(a, players[j]))) j,
      ];
      final ga = points[a]!;
      final target = groupPosition[a]! + groupSize[ga]! ~/ 2;
      int key(int j) {
        final other = players[j];
        return points[other] == ga && topHalf(other) == topHalf(a) ? 1 : 0;
      }

      // Score difference in half points; an absolute colour clash costs as
      // much as half a point, so it is avoided when a close alternative
      // exists but never blocks a pairing.
      int cost(int other) =>
          (ga - points[other]!).abs() +
          (ChessColorService.absoluteClash(colors[a]!, colors[other]!) ? 1 : 0);

      options.sort((x, y) {
        final bx = players[x];
        final by = players[y];
        var order = cost(bx).compareTo(cost(by));
        if (order == 0) {
          order = ChessColorService.penalty(
            colors[a]!,
            colors[bx]!,
          ).compareTo(ChessColorService.penalty(colors[a]!, colors[by]!));
        }
        if (order == 0) order = key(x).compareTo(key(y));
        if (order == 0 && points[bx] == ga && points[by] == ga) {
          order = (groupPosition[bx]! - target).abs().compareTo(
            (groupPosition[by]! - target).abs(),
          );
        }
        if (order == 0) order = x.compareTo(y);
        return order;
      });
      return options;
    });
  }

  /// One-round lookahead: after [pairs] are played, can every player still be
  /// paired (with some bye for an odd field) without a rematch?
  bool _nextRoundPairable(List<(int, int)> pairs) {
    final after = {...met, for (final p in pairs) SwissEngine._key(p.$1, p.$2)};
    bool pairable(List<int> group) {
      final lists = [
        for (var i = 0; i < group.length; i++)
          [
            for (var j = i + 1; j < group.length; j++)
              if (!after.contains(SwissEngine._key(group[i], group[j]))) j,
          ],
      ];
      if (_lookaheadLeft <= 0) return false;
      final result = matchPreferences(lists, budget: _lookaheadSlice);
      _lookaheadLeft -= result.nodes;
      return result.pairs != null;
    }

    if (allPlayers.length.isEven) return pairable(allPlayers);
    for (final rest in allPlayers.reversed) {
      if (pairable([...allPlayers]..remove(rest))) return true;
    }
    return false;
  }
}

/// Depth-first backtracking over preference lists, on indices 0..n-1.
///
/// The lowest unpaired index always chooses first and tries its candidates
/// (higher indices only) in order. Sub-sets of players already proven
/// unpairable are memoised by bitmask, and at most [budget] nodes are
/// expanded, so the search always terminates quickly for up to 32 players.
({List<(int, int)>? pairs, int nodes, bool limitReached}) matchPreferences(
  List<List<int>> candidates, {
  int budget = 200000,
  bool Function(List<(int, int)> pairs)? accept,
}) {
  final n = candidates.length;
  if (n.isOdd) return (pairs: null, nodes: 0, limitReached: false);
  // With [accept] the result of a sub-set depends on the pairs chosen
  // before it, so failed sub-sets are only memoised without [accept].
  final failed = <int>{};
  final chosen = <(int, int)>[];
  var nodes = 0;
  bool solve(int mask) {
    if (mask == 0) return accept == null || accept(List.of(chosen));
    if (accept == null && failed.contains(mask)) return false;
    if (++nodes > budget) throw _SearchLimit();
    var i = 0;
    while (mask & (1 << i) == 0) {
      i++;
    }
    for (final j in candidates[i]) {
      if (j <= i || mask & (1 << j) == 0) continue;
      chosen.add((i, j));
      if (solve(mask & ~(1 << i) & ~(1 << j))) return true;
      chosen.removeLast();
    }
    if (accept == null) failed.add(mask);
    return false;
  }

  try {
    final found = solve((1 << n) - 1);
    return (pairs: found ? chosen : null, nodes: nodes, limitReached: false);
  } on _SearchLimit {
    return (pairs: null, nodes: nodes, limitReached: true);
  }
}
