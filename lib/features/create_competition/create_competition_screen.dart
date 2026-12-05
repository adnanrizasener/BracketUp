import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/navigation/app_navigation.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../../shared/widgets/competition_widgets.dart';
import '../chess/domain/chess_settings.dart';
import '../chess/presentation/chess_settings_screen.dart';
import '../competition/presentation/preview_session.dart';

class _Draft {
  String? game;
  String name = '';
  int teamSize = 1;
  String format = 'Season Tracker';
  String winPoints = '3';
  String drawPoints = '1';
  String lossPoints = '0';
  bool winnerOnly = false;
  bool showStats = true;
  final List<String> players = [];

  /// Chess: null rounds means "recommended for the player count".
  int? chessRounds;
  ChessPairingMode pairingMode = ChessPairingMode.random;
  List<ChessTieBreak> tieBreaks = ChessSettings.defaultTieBreaks;
  final Map<String, int> elo = {};
  bool get chess => game == 'Chess';
  ChessSettings chessSettings(int drawSeed) => ChessSettings(
    rounds: chessRounds ?? ChessSettings.suggestedRounds(players.length),
    pairingMode: pairingMode,
    tieBreaks: tieBreaks,
    drawSeed: drawSeed,
  );
  List<String> get chessErrors =>
      chess ? chessSettings(0).validate(players.length) : const [];
  bool get dirty => game != null || name.isNotEmpty || players.isNotEmpty;
}

/// A separate route per step preserves Android back and entered form values.
class CreateCompetitionScreen extends StatefulWidget {
  const CreateCompetitionScreen({super.key, required this.onCreate});
  final Future<void> Function(CompetitionPreview) onCreate;
  @override
  State<CreateCompetitionScreen> createState() =>
      _CreateCompetitionScreenState();
}

class _CreateCompetitionScreenState extends State<CreateCompetitionScreen> {
  final _draft = _Draft();
  Future<void> _next() async {
    final result = await AppNavigation.open<CompetitionPreview>(
      context,
      _WizardStep(draft: _draft, step: 1, onCreate: widget.onCreate),
    );
    if (result != null && mounted) Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) => UnsavedChanges(
    dirty: _draft.dirty,
    child: AppScaffold(
      title: 'Select Game',
      subtitle: 'Choose what you want to track',
      footer: PageActions(onNext: _draft.game == null ? null : _next),
      children: [
        for (final game in const {
          'Football': 'FIFA / EA FC',
          'Basketball': 'NBA 2K / Blacktop',
          'Chess': 'Pairings and rounds',
          'Custom Game': 'Billiards, table tennis, and more',
        }.entries)
          GameCard(
            name: game.key,
            description: game.value,
            selected: _draft.game == game.key,
            onTap: () => setState(() {
              _draft.game = game.key;
              _draft.format = game.key == 'Chess'
                  ? 'Swiss'
                  : game.key == 'Custom Game'
                  ? 'Free Play'
                  : 'Season Tracker';
              if (game.key == 'Chess') _draft.teamSize = 1;
            }),
          ),
      ],
    ),
  );
}

class _WizardStep extends StatefulWidget {
  const _WizardStep({
    required this.draft,
    required this.step,
    required this.onCreate,
  });
  final Future<void> Function(CompetitionPreview) onCreate;
  final _Draft draft;
  final int step;
  @override
  State<_WizardStep> createState() => _WizardStepState();
}

class _WizardStepState extends State<_WizardStep> {
  bool _saving = false;
  final _form = GlobalKey<FormState>();
  _Draft get draft => widget.draft;
  bool get custom => draft.game == 'Custom Game';

  Future<void> _next() async {
    if (!(_form.currentState?.validate() ?? true)) return;
    final result = await AppNavigation.open<CompetitionPreview>(
      context,
      _WizardStep(
        draft: draft,
        step: widget.step + 1,
        onCreate: widget.onCreate,
      ),
    );
    if (result != null && mounted) Navigator.pop(context, result);
  }

  Future<void> _addPlayer() async {
    if (draft.chess) {
      final entry = await askChessPlayer(context, draft.players);
      if (entry != null && mounted) {
        setState(() {
          draft.players.add(entry.$1);
          if (entry.$2 != null) draft.elo[entry.$1] = entry.$2!;
        });
      }
      return;
    }
    final name = await askPlayerName(context, draft.players);
    if (name != null && mounted) setState(() => draft.players.add(name));
  }

  Future<void> _create() async {
    if (_saving) return;
    setState(() => _saving = true);
    final competition = CompetitionPreview(
      name: draft.name.trim(),
      game: draft.game!,
      format: draft.format,
      teamSize: draft.teamSize,
      players: [...draft.players],
      winnerOnly: draft.winnerOnly,
      showStats: draft.showStats,
      winPoints: draft.winPoints,
      drawPoints: draft.drawPoints,
      lossPoints: draft.lossPoints,
      chessSettings: draft.chess
          ? draft.chessSettings(math.Random().nextInt(1 << 31))
          : null,
      initialElo: draft.chess ? draft.elo : null,
    );
    try {
      await widget.onCreate(competition);
      if (mounted) Navigator.pop(context, competition);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save competition. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      'Select Game',
      'Basic Information',
      'Format & Rules',
      'Custom Rules',
      'Players & Review',
    ];
    return AppScaffold(
      title: titles[widget.step],
      subtitle: switch (widget.step) {
        1 => 'Competition details',
        2 => 'Available formats depend on game',
        3 => '${draft.game} • ${draft.format}',
        _ => 'Add participants • Maximum 32',
      },
      footer: PageActions(
        label: widget.step == 4 ? 'Create' : 'Next',
        onNext: _saving
            ? null
            : widget.step == 4
            ? (draft.players.length >= draft.teamSize * 2 &&
                      draft.chessErrors.isEmpty
                  ? _create
                  : null)
            : _next,
      ),
      children: [
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final child in _content()) ...[
                child,
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _content() => switch (widget.step) {
    1 => [
      const SectionTitle('Competition name'),
      TextFormField(
        initialValue: draft.name,
        maxLength: 60,
        decoration: const InputDecoration(
          labelText: 'Competition name',
          hintText: 'e.g. PS Cafe League',
        ),
        onChanged: (value) => draft.name = value,
        validator: (value) => value == null || value.trim().isEmpty
            ? 'Enter a competition name'
            : null,
      ),
      const SectionTitle('Game'),
      ChoiceCard(title: draft.game!, subtitle: 'Selected game'),
      const SectionTitle('Match format'),
      for (final size in [1, if (draft.game != 'Chess') 2])
        ChoiceCard(
          title: '$size vs $size',
          subtitle: size == 1 ? 'Two players' : 'Temporary teams each match',
          selected: draft.teamSize == size,
          onTap: () => setState(() => draft.teamSize = size),
        ),
    ],
    2 => [
      for (final option in _formats.entries)
        ChoiceCard(
          title: option.key,
          subtitle: option.value,
          selected: draft.format == option.key,
          onTap: () => setState(() => draft.format = option.key),
        ),
      const InfoPanel(
        'Chess supports Swiss. Custom Game supports Free Play, League and Knockout.',
      ),
    ],
    3 => [
      if (draft.format == 'Season Tracker' || draft.format == 'League') ...[
        _number(
          'Win points',
          draft.winPoints,
          (value) => draft.winPoints = value,
        ),
        if (draft.game != 'Basketball')
          _number(
            'Draw points',
            draft.drawPoints,
            (value) => draft.drawPoints = value,
          ),
        _number(
          'Loss points',
          draft.lossPoints,
          (value) => draft.lossPoints = value,
        ),
        ChoiceCard(
          title: 'Ranking',
          subtitle: draft.format == 'Season Tracker' ? 'PPM' : 'Points',
        ),
        if (draft.format == 'Season Tracker')
          const ChoiceCard(title: 'Minimum matches', subtitle: '10'),
      ],
      if (custom) ...[
        const SectionTitle('Result entry'),
        ChoiceCard(
          title: 'Score',
          subtitle: 'Record a numeric result',
          selected: !draft.winnerOnly,
          onTap: () => setState(() => draft.winnerOnly = false),
        ),
        ChoiceCard(
          title: 'Winner only',
          subtitle: 'No numeric score required',
          selected: draft.winnerOnly,
          onTap: () => setState(() => draft.winnerOnly = true),
        ),
        if (draft.format == 'Free Play')
          SwitchListTile.adaptive(
            title: const Text('Show Stats'),
            value: draft.showStats,
            onChanged: (value) => setState(() => draft.showStats = value),
          ),
      ],
      if (draft.chess) ...[
        const SectionTitle('Rounds'),
        ChessRoundsField(
          value: draft.chessRounds,
          allowRecommended: true,
          onChanged: (value) => setState(() => draft.chessRounds = value),
        ),
        ChessRulesFields(
          pairingMode: draft.pairingMode,
          tieBreaks: draft.tieBreaks,
          onPairingMode: (mode) => setState(() => draft.pairingMode = mode),
          onTieBreaks: (order) => setState(() => draft.tieBreaks = order),
        ),
      ],
      InfoPanel(
        draft.format == 'Free Play'
            ? 'No fixtures, minimum matches or required champion. Statistics are optional.'
            : draft.format == 'Knockout'
            ? 'Winners advance through the elimination bracket.'
            : draft.chess
            ? 'Simplified Swiss: win 1, draw ½, loss 0, bye 1. No repeat pairings. The round count is checked against the number of players.'
            : 'Rules lock once the first match is saved. Team assignment is chosen per match.',
      ),
    ],
    _ => [
      for (final name in draft.players)
        if (draft.chess)
          ChoiceCard(
            title: name,
            subtitle: draft.elo[name] == null
                ? 'Unrated'
                : 'Elo ${draft.elo[name]}',
            trailing: IconButton(
              tooltip: 'Remove $name',
              onPressed: () => setState(() {
                draft.players.remove(name);
                draft.elo.remove(name);
              }),
              icon: const Icon(Icons.close),
            ),
          )
        else
          PlayerTile(
            name: name,
            onRemove: () => setState(() => draft.players.remove(name)),
          ),
      if (draft.players.isEmpty)
        const InfoPanel('Add players to your competition.'),
      AppButton(
        label: '+ Add Player',
        outlined: true,
        onPressed: draft.players.length >= 32 ? null : _addPlayer,
      ),
      InfoPanel(
        '${draft.game} • ${draft.teamSize}v${draft.teamSize} • ${draft.format}\n'
        '${draft.players.length} players • At least ${draft.teamSize * 2} required',
      ),
      if (draft.chess && draft.players.length >= ChessSettings.minPlayers)
        InfoPanel(
          '${draft.chessSettings(0).rounds} rounds'
          '${draft.chessRounds == null ? ' (recommended)' : ''} • '
          '${draft.pairingMode == ChessPairingMode.elo ? 'Elo seeding' : 'Random draw'} • '
          'Tie-breaks: ${ChessSettings.tieBreakLabel(draft.tieBreaks)}',
        ),
      if (draft.players.length >= ChessSettings.minPlayers)
        for (final error in draft.chessErrors) InfoPanel(error),
    ],
  };

  Map<String, String> get _formats => draft.game == 'Chess'
      ? {'Swiss': 'Pairings, rounds and chess standings'}
      : custom
      ? {
          'Free Play': 'No fixtures • Record any match',
          'League': 'Round Robin • Ranking table',
          'Knockout': 'Elimination bracket',
        }
      : {
          'Season Tracker': 'Record matches whenever you play',
          'Round Robin': 'Everyone faces everyone',
          'Knockout': 'Winner advances',
        };

  Widget _number(String label, String initial, ValueChanged<String> changed) =>
      TextFormField(
        initialValue: initial,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(labelText: label),
        onChanged: changed,
        validator: (value) =>
            int.tryParse(value ?? '') == null || int.parse(value!) < 0
            ? 'Enter a non-negative number'
            : null,
      );
}
