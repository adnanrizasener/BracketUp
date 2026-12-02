import 'dart:math' as math;

import '../../../data/chess_integration.dart';

/// Elo is an optional seeding value only. Ratings are never updated (v1.0).
abstract final class ChessEloService {
  /// Reproducible draw: Fisher-Yates over players ordered by ID, using the
  /// stored seed. The same seed always gives the same order after a restart.
  static List<ChessPlayer> drawOrder(List<ChessPlayer> players, int seed) {
    final order = [...players]..sort((a, b) => a.id.compareTo(b.id));
    final random = math.Random(seed);
    for (var i = order.length - 1; i > 0; i--) {
      final j = random.nextInt(i + 1);
      final swap = order[i];
      order[i] = order[j];
      order[j] = swap;
    }
    return order;
  }

  /// Starting rank list (index 0 = top seed).
  ///
  /// Elo mode: rated players by Elo descending; equal ratings keep their drawn
  /// order. Unrated players follow every rated player, in drawn order.
  /// Random mode: the seeded draw only; Elo values are ignored.
  static List<ChessPlayer> startingOrder(
    List<ChessPlayer> players,
    ChessSettings settings,
  ) {
    final drawn = drawOrder(players, settings.drawSeed);
    if (settings.pairingMode == ChessPairingMode.random) return drawn;
    final position = {for (var i = 0; i < drawn.length; i++) drawn[i].id: i};
    return [...drawn]..sort((a, b) {
      if (a.elo != null && b.elo == null) return -1;
      if (a.elo == null && b.elo != null) return 1;
      if (a.elo != null && b.elo != null && a.elo != b.elo) {
        return b.elo!.compareTo(a.elo!);
      }
      return position[a.id]!.compareTo(position[b.id]!);
    });
  }
}
