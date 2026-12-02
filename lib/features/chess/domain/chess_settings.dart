import 'dart:math' as math;

/// How the first-round starting order is produced.
enum ChessPairingMode {
  /// Rated players by Elo (highest first); unrated players follow in drawn order.
  elo,

  /// Seeded random draw. The seed is stored, so the order is reproducible.
  random,
}

enum ChessTieBreak { buchholz, sonnebornBerger }

extension ChessTieBreakLabel on ChessTieBreak {
  String get label => switch (this) {
    ChessTieBreak.buchholz => 'Buchholz',
    ChessTieBreak.sonnebornBerger => 'Sonneborn-Berger',
  };
  String get short => switch (this) {
    ChessTieBreak.buchholz => 'BH',
    ChessTieBreak.sonnebornBerger => 'SB',
  };
  String get key => switch (this) {
    ChessTieBreak.buchholz => 'buchholz',
    ChessTieBreak.sonnebornBerger => 'sonneborn_berger',
  };
}

/// Chess settings for a Simplified Swiss tournament. Pure data, no storage.
class ChessSettings {
  const ChessSettings({
    required this.rounds,
    this.pairingMode = ChessPairingMode.random,
    this.tieBreaks = defaultTieBreaks,
    this.drawSeed = 0,
  });

  static const minPlayers = 2;
  static const maxPlayers = 32;
  static const minElo = 100;
  static const maxElo = 3500;
  static const defaultTieBreaks = [
    ChessTieBreak.buchholz,
    ChessTieBreak.sonnebornBerger,
  ];

  /// Selectable tie-break orders, shown to the organiser.
  static const tieBreakOptions = <List<ChessTieBreak>>[
    [ChessTieBreak.buchholz, ChessTieBreak.sonnebornBerger],
    [ChessTieBreak.sonnebornBerger, ChessTieBreak.buchholz],
    [ChessTieBreak.buchholz],
    [ChessTieBreak.sonnebornBerger],
    [],
  ];

  final int rounds;
  final ChessPairingMode pairingMode;
  final List<ChessTieBreak> tieBreaks;
  final int drawSeed;

  /// Without rematches an even field can play at most N-1 rounds; an odd field
  /// at most N rounds (every player rests once, as in a round robin).
  static int maxRounds(int players) =>
      players < minPlayers ? 0 : (players.isEven ? players - 1 : players);

  /// ceil(log2 N) rounds, the usual Swiss length, clamped to the legal range.
  static int suggestedRounds(int players) {
    if (players < minPlayers) return 1;
    final log = (math.log(players) / math.ln2).ceil();
    return log.clamp(1, maxRounds(players));
  }

  static String? validateElo(int? elo) =>
      elo == null || (elo >= minElo && elo <= maxElo)
      ? null
      : 'Elo must be a whole number from $minElo to $maxElo.';

  /// Parses user input: empty means unrated.
  static (int?, String?) parseElo(String text) {
    final value = text.trim();
    if (value.isEmpty) return (null, null);
    final elo = int.tryParse(value);
    if (elo == null) return (null, validateElo(-1));
    return (elo, validateElo(elo));
  }

  /// Returns every problem; empty when the settings can be used.
  List<String> validate(int playerCount, {int playedRounds = 0}) {
    final errors = <String>[];
    if (playerCount < minPlayers || playerCount > maxPlayers) {
      errors.add('Chess tournaments need $minPlayers-$maxPlayers players.');
    }
    final max = maxRounds(playerCount);
    if (rounds < 1 || (playerCount >= minPlayers && rounds > max)) {
      errors.add(
        playerCount >= minPlayers
            ? 'Choose 1-$max rounds for $playerCount players.'
            : 'Choose at least 1 round.',
      );
    }
    if (rounds < playedRounds) {
      errors.add(
        '$playedRounds rounds already exist. Choose at least that many.',
      );
    }
    if (tieBreaks.toSet().length != tieBreaks.length) {
      errors.add('Each tie-break can be selected once.');
    }
    return errors;
  }

  ChessSettings copyWith({
    int? rounds,
    ChessPairingMode? pairingMode,
    List<ChessTieBreak>? tieBreaks,
    int? drawSeed,
  }) => ChessSettings(
    rounds: rounds ?? this.rounds,
    pairingMode: pairingMode ?? this.pairingMode,
    tieBreaks: tieBreaks ?? this.tieBreaks,
    drawSeed: drawSeed ?? this.drawSeed,
  );

  static String tieBreakLabel(List<ChessTieBreak> order) => order.isEmpty
      ? 'None'
      : order.map((tieBreak) => tieBreak.label).join(' → ');

  static String encodeTieBreaks(List<ChessTieBreak> order) =>
      order.map((tieBreak) => tieBreak.key).join(',');

  static List<ChessTieBreak> decodeTieBreaks(String value) => [
    for (final key in value.split(','))
      for (final tieBreak in ChessTieBreak.values)
        if (tieBreak.key == key.trim()) tieBreak,
  ];

  @override
  bool operator ==(Object other) =>
      other is ChessSettings &&
      other.rounds == rounds &&
      other.pairingMode == pairingMode &&
      other.drawSeed == drawSeed &&
      encodeTieBreaks(other.tieBreaks) == encodeTieBreaks(tieBreaks);

  @override
  int get hashCode =>
      Object.hash(rounds, pairingMode, drawSeed, encodeTieBreaks(tieBreaks));
}
