import 'package:flutter/material.dart';

import '../../../app/navigation/app_navigation.dart';
import '../../../data/chess_integration.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../application/chess_controller.dart';

/// Results of one round: 1–0, ½–½ or 0–1 per board, saved together.
class ChessRoundDetailsScreen extends StatefulWidget {
  const ChessRoundDetailsScreen({
    super.key,
    required this.controller,
    required this.roundNumber,
    required this.title,
  });
  final ChessController controller;
  final int roundNumber;

  /// Tournament name, shown in the subtitle.
  final String title;
  @override
  State<ChessRoundDetailsScreen> createState() =>
      _ChessRoundDetailsScreenState();
}

class _ChessRoundDetailsScreenState extends State<ChessRoundDetailsScreen> {
  static const _choices = [
    ChessOutcome.whiteWin,
    ChessOutcome.draw,
    ChessOutcome.blackWin,
  ];
  final Map<int, ChessOutcome?> _edits = {};
  bool _saving = false;

  /// Rebuilds the dropdowns from stored data after a rejected save.
  int _generation = 0;

  ChessController get controller => widget.controller;
  ChessRoundData? get _round => controller.state?.rounds
      .where((r) => r.number == widget.roundNumber)
      .firstOrNull;
  bool get _latest => widget.roundNumber == controller.generatedRounds;
  bool get _readOnly => controller.finished;

  ChessOutcome? _value(ChessBoardData board) =>
      _edits.containsKey(board.board) ? _edits[board.board] : board.outcome;

  Map<int, ChessOutcome?> get _changes => {
    for (final board in _round?.games ?? const <ChessBoardData>[])
      if (_edits.containsKey(board.board) &&
          _edits[board.board] != board.outcome)
        board.board: _edits[board.board],
  };

  Future<void> _save() async {
    final round = _round;
    if (round == null || _saving) return;
    final changes = _changes;
    if (changes.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    final missing = round.games.where((b) => _value(b) == null).length;
    if (missing > 0) {
      if (!_latest) {
        _show('Every game in round ${round.number} needs a result.');
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Save partial results?'),
          content: Text(
            '$missing game(s) still have no result. The next round can only be generated when every result is entered.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _saving = true);
    final error = await controller.saveResults(round.number, changes);
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      setState(() {
        _edits.clear();
        _generation++;
      });
      _show(error);
      return;
    }
    _edits.clear();
    Navigator.of(context).pop();
  }

  void _show(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, child) {
      final round = _round;
      return UnsavedChanges(
        dirty: _changes.isNotEmpty && !_saving,
        child: AppScaffold(
          title: 'Chess Round Details',
          subtitle:
              '${widget.title} • Round ${widget.roundNumber} of ${controller.totalRounds}',
          footer: PageActions(
            label: 'Save Round',
            onNext: round == null || _readOnly || _saving || controller.busy
                ? null
                : _save,
          ),
          children: [
            const SectionTitle('Results'),
            if (round == null)
              const InfoPanel('This round is not available.')
            else ...[
              for (final board in round.games)
                DropdownButtonFormField<String>(
                  key: ValueKey(
                    'board-${round.number}-${board.board}-${board.outcome}-$_generation',
                  ),
                  initialValue: _value(board)?.name,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText:
                        'Board ${board.board}: ${controller.playerName(board.whitePlayerId)} (W) vs ${controller.playerName(board.blackPlayerId!)} (B)',
                  ),
                  hint: const Text('No result'),
                  items: [
                    for (final outcome in _choices)
                      DropdownMenuItem(
                        value: outcome.name,
                        child: Text(_describe(outcome, board)),
                      ),
                  ],
                  onChanged: _readOnly
                      ? null
                      : (value) => setState(() {
                          _edits[board.board] = ChessOutcome.values.byName(
                            value!,
                          );
                        }),
                ),
              if (round.bye != null)
                ChoiceCard(
                  title:
                      '${controller.playerName(round.bye!.whitePlayerId)} • Bye',
                  subtitle:
                      'Board ${round.bye!.board} • 1 point, not counted as a win',
                ),
              if (round.games.isNotEmpty &&
                  round.games.every((b) => _value(b) != null))
                const InfoPanel('All results entered.')
              else
                InfoPanel(
                  '${round.games.where((b) => _value(b) == null).length} result(s) missing.',
                ),
            ],
            InfoPanel(
              _readOnly
                  ? 'This tournament is completed. Results are read-only.'
                  : 'Win = 1 point, draw = ½ point, loss = 0. A bye gives 1 point. Standings update when the round is saved.',
            ),
          ],
        ),
      );
    },
  );

  String _describe(ChessOutcome outcome, ChessBoardData board) {
    final white = controller.playerName(board.whitePlayerId);
    final black = controller.playerName(board.blackPlayerId!);
    return switch (outcome) {
      ChessOutcome.whiteWin => '1–0 • $white wins',
      ChessOutcome.draw => '½–½ • Draw',
      ChessOutcome.blackWin => '0–1 • $black wins',
      ChessOutcome.bye => 'Bye',
    };
  }
}

/// Opens the details of a round from anywhere in the chess screens.
Future<void> openChessRound(
  BuildContext context,
  ChessController controller,
  int round,
  String title,
) => AppNavigation.open<void>(
  context,
  ChessRoundDetailsScreen(
    controller: controller,
    roundNumber: round,
    title: title,
  ),
);
