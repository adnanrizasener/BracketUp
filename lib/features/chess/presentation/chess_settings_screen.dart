import 'package:flutter/material.dart';

import '../../../app/navigation/app_navigation.dart';
import '../../../data/chess_integration.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../application/chess_controller.dart';

/// Rounds selector with − / + buttons. [value] null means "Recommended".
class ChessRoundsField extends StatelessWidget {
  const ChessRoundsField({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 1,
    this.max = ChessSettings.maxPlayers - 1,
    this.allowRecommended = false,
    this.enabled = true,
  });
  final int? value;
  final ValueChanged<int?> onChanged;
  final int min;
  final int max;
  final bool allowRecommended;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final current = value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (allowRecommended) ...[
          ChoiceCard(
            title: 'Recommended rounds',
            subtitle: 'About log₂(players), set when the tournament is created',
            selected: current == null,
            onTap: enabled ? () => onChanged(null) : null,
          ),
          const SizedBox(height: 12),
        ],
        AppCard(
          selected: current != null && allowRecommended,
          padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Rounds',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      current == null ? 'Recommended' : '$current rounds',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Fewer rounds',
                onPressed: !enabled || (current ?? min) <= min
                    ? null
                    : () => onChanged((current ?? min + 1) - 1),
                icon: const Icon(Icons.remove_circle_outline),
              ),
              IconButton(
                tooltip: 'More rounds',
                onPressed: !enabled || (current != null && current >= max)
                    ? null
                    : () => onChanged(current == null ? min : current + 1),
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Pairing mode and tie-break order. Shared by creation and settings screens.
class ChessRulesFields extends StatelessWidget {
  const ChessRulesFields({
    super.key,
    required this.pairingMode,
    required this.tieBreaks,
    required this.onPairingMode,
    required this.onTieBreaks,
    this.pairingLocked = false,
  });
  final ChessPairingMode pairingMode;
  final List<ChessTieBreak> tieBreaks;
  final ValueChanged<ChessPairingMode> onPairingMode;
  final ValueChanged<List<ChessTieBreak>> onTieBreaks;
  final bool pairingLocked;

  @override
  Widget build(BuildContext context) {
    final selected = ChessSettings.encodeTieBreaks(tieBreaks);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Round 1 pairing'),
        const SizedBox(height: 8),
        ChoiceCard(
          title: 'Elo seeding',
          subtitle: 'Highest rating is top seed. Unrated players follow in drawn order.',
          selected: pairingMode == ChessPairingMode.elo,
          onTap: pairingLocked
              ? null
              : () => onPairingMode(ChessPairingMode.elo),
        ),
        const SizedBox(height: 12),
        ChoiceCard(
          title: 'Random draw',
          subtitle: 'Players are drawn by lot. Elo is ignored for pairing.',
          selected: pairingMode == ChessPairingMode.random,
          onTap: pairingLocked
              ? null
              : () => onPairingMode(ChessPairingMode.random),
        ),
        if (pairingLocked) ...[
          const SizedBox(height: 12),
          const InfoPanel('The starting order is locked after round 1.'),
        ],
        const SizedBox(height: 12),
        const SectionTitle('Tie-breaks'),
        const SizedBox(height: 8),
        for (final option in ChessSettings.tieBreakOptions) ...[
          ChoiceCard(
            title: ChessSettings.tieBreakLabel(option),
            subtitle: option.isEmpty
                ? 'Points, then starting rank'
                : 'Applied in this order when points are equal',
            selected: ChessSettings.encodeTieBreaks(option) == selected,
            onTap: () => onTieBreaks(option),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

/// Competition Settings → Rules for a chess tournament.
class ChessSettingsScreen extends StatefulWidget {
  const ChessSettingsScreen({super.key, required this.controller});
  final ChessController controller;
  @override
  State<ChessSettingsScreen> createState() => _ChessSettingsScreenState();
}

class _ChessSettingsScreenState extends State<ChessSettingsScreen> {
  late ChessSettings _settings = widget.controller.state!.settings;
  bool _dirty = false;

  void _change(ChessSettings next) => setState(() {
    _settings = next;
    _dirty = true;
  });

  Future<void> _save() async {
    final error = await widget.controller.saveSettings(_settings);
    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    _dirty = false;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, child) {
      final controller = widget.controller;
      final state = controller.state!;
      final players = state.players.length;
      final max = ChessSettings.maxRounds(players);
      final min = controller.generatedRounds < 1
          ? 1
          : controller.generatedRounds;
      final errors = _settings.validate(
        players,
        playedRounds: controller.generatedRounds,
      );
      return UnsavedChanges(
        dirty: _dirty,
        child: AppScaffold(
          title: 'Chess Settings',
          subtitle: 'Simplified Swiss • $players players',
          footer: PageActions(
            label: 'Save',
            onNext:
                controller.finished ||
                    controller.busy ||
                    errors.isNotEmpty ||
                    !_dirty
                ? null
                : _save,
          ),
          children: [
            ChessRoundsField(
              value: _settings.rounds,
              min: min,
              max: max < min ? min : max,
              enabled: !controller.finished,
              onChanged: (value) => _change(_settings.copyWith(rounds: value)),
            ),
            InfoPanel(
              'Recommended: ${ChessSettings.suggestedRounds(players)} rounds. '
              'Maximum without repeat games: $max.',
            ),
            ChessRulesFields(
              pairingMode: _settings.pairingMode,
              tieBreaks: _settings.tieBreaks,
              pairingLocked:
                  controller.generatedRounds > 0 || controller.finished,
              onPairingMode: (mode) =>
                  _change(_settings.copyWith(pairingMode: mode)),
              onTieBreaks: (order) =>
                  _change(_settings.copyWith(tieBreaks: order)),
            ),
            for (final error in errors) InfoPanel(error),
          ],
        ),
      );
    },
  );
}

/// Name + optional Elo. Returns null when cancelled.
Future<(String, int?)?> askChessPlayer(
  BuildContext context,
  List<String> existing, {
  String? title,
  String? initialName,
  int? initialElo,
  bool editName = true,
}) async {
  final name = TextEditingController(text: initialName);
  final elo = TextEditingController(text: initialElo?.toString() ?? '');
  final formKey = GlobalKey<FormState>();
  final value = await showDialog<(String, int?)>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title ?? 'Add Player'),
      content: Form(
        key: formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: name,
                enabled: editName,
                autofocus: editName,
                maxLength: 40,
                decoration: const InputDecoration(labelText: 'Player name'),
                validator: (value) {
                  if (!editName) return null;
                  if (value == null || value.trim().isEmpty) {
                    return 'Enter a player name';
                  }
                  if (existing.any(
                    (n) => n.toLowerCase() == value.trim().toLowerCase(),
                  )) {
                    return 'Player already added';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: elo,
                autofocus: !editName,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Elo (optional)',
                  hintText: 'e.g. 1500',
                ),
                validator: (value) => ChessSettings.parseElo(value ?? '').$2,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (formKey.currentState!.validate()) {
              Navigator.pop(context, (
                name.text.trim(),
                ChessSettings.parseElo(elo.text).$1,
              ));
            }
          },
          child: Text(editName ? 'Add' : 'Save'),
        ),
      ],
    ),
  );
  // Let the dialog finish its exit animation before disposing its fields.
  await Future<void>.delayed(const Duration(milliseconds: 300));
  name.dispose();
  elo.dispose();
  return value;
}

/// Opens the chess settings page.
Future<void> openChessSettings(
  BuildContext context,
  ChessController controller,
) => AppNavigation.open<void>(
  context,
  ChessSettingsScreen(controller: controller),
);
