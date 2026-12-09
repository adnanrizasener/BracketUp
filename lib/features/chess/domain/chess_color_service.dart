import '../../../data/chess_integration.dart';

enum ChessColor { white, black }

/// Colours a player has had in played games, in round order. Byes are skipped.
class ChessColorHistory {
  ChessColorHistory([List<ChessColor>? colors]) : colors = colors ?? [];
  final List<ChessColor> colors;
  int get whites => colors.where((c) => c == ChessColor.white).length;
  int get blacks => colors.length - whites;

  /// Positive: more whites than blacks.
  int get balance => whites - blacks;
  ChessColor? get last => colors.isEmpty ? null : colors.last;

  /// Length of the run of identical colours at the end of the history.
  int get streak {
    if (colors.isEmpty) return 0;
    var count = 0;
    for (var i = colors.length - 1; i >= 0 && colors[i] == colors.last; i--) {
      count++;
    }
    return count;
  }

  /// How much the player should get white next (negative: wants black).
  /// Balance dominates; the last colour and long streaks add weight.
  int get whitePreference {
    var score = -2 * balance;
    if (last == ChessColor.black) score += 1;
    if (last == ChessColor.white) score -= 1;
    if (streak >= 2) score += last == ChessColor.black ? 2 : -2;
    return score;
  }
}

/// Colour balancing. It is an optimisation applied after the pairing is
/// legal: it never forbids an otherwise valid pairing.
abstract final class ChessColorService {
  static Map<int, ChessColorHistory> histories(
    Iterable<int> playerIds,
    List<ChessRoundData> rounds,
  ) {
    final result = {for (final id in playerIds) id: ChessColorHistory()};
    final ordered = [...rounds]..sort((a, b) => a.number.compareTo(b.number));
    for (final round in ordered) {
      for (final board in round.games) {
        result[board.whitePlayerId]?.colors.add(ChessColor.white);
        result[board.blackPlayerId!]?.colors.add(ChessColor.black);
      }
    }
    return result;
  }

  /// True when the player must not get the same colour again if avoidable:
  /// two more of one colour, or the same colour twice in a row.
  static bool absoluteNeed(ChessColorHistory h) =>
      h.balance.abs() >= 2 || h.streak >= 2;

  /// Both players absolutely need the same colour: one of them will end up
  /// unbalanced. Used to weigh pairings, never to forbid them.
  static bool absoluteClash(ChessColorHistory a, ChessColorHistory b) =>
      absoluteNeed(a) &&
      absoluteNeed(b) &&
      a.whitePreference.sign == b.whitePreference.sign &&
      a.whitePreference != 0;

  /// Cost of pairing two players whose colour wishes collide (0 = no clash).
  static int penalty(ChessColorHistory a, ChessColorHistory b) {
    final pa = a.whitePreference;
    final pb = b.whitePreference;
    if (pa == 0 || pb == 0 || pa.sign != pb.sign) return 0;
    var cost = pa.abs() < pb.abs() ? pa.abs() : pb.abs();
    // Three identical colours in a row is the strongest thing to avoid.
    if (a.streak >= 2 && b.streak >= 2 && a.last == b.last) cost += 4;
    return cost;
  }

  /// Returns true when [higher] (the better-ranked player) gets white.
  /// Ties with no colour information alternate by board: the higher-ranked
  /// player gets white on odd boards and black on even boards.
  static bool higherGetsWhite(
    ChessColorHistory higher,
    ChessColorHistory lower,
    int boardNumber,
  ) {
    final ph = higher.whitePreference;
    final pl = lower.whitePreference;
    if (ph != pl) return ph > pl;
    if (higher.last != null &&
        lower.last != null &&
        higher.last != lower.last) {
      return higher.last == ChessColor.black;
    }
    return boardNumber.isOdd;
  }
}
