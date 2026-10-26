import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/navigation/app_navigation.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../../shared/widgets/competition_widgets.dart';
import '../competition/presentation/preview_session.dart';

class MatchSetupScreen extends StatefulWidget {
  const MatchSetupScreen({
    super.key,
    required this.competition,
    required this.session,
  });
  final CompetitionPreview competition;
  final PreviewSession session;
  @override
  State<MatchSetupScreen> createState() => _MatchSetupScreenState();
}

class _MatchSetupScreenState extends State<MatchSetupScreen> {
  late final List<String?> _sides = List.generate(
    widget.competition.teamSize * 2,
    (index) => widget.competition.players.length > index
        ? widget.competition.players[index]
        : null,
  );
  final _homeClub = TextEditingController();
  final _awayClub = TextEditingController();
  bool _manual = true;
  bool _dirty = false;
  bool get _valid =>
      _sides.every((name) => name != null) &&
      _sides.toSet().length == _sides.length;

  @override
  void dispose() {
    _homeClub.dispose();
    _awayClub.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    final size = widget.competition.teamSize;
    final saved = await AppNavigation.open<bool>(
      context,
      MatchResultScreen(
        competition: widget.competition,
        session: widget.session,
        home: _sides.take(size).join(' + '),
        away: _sides.skip(size).join(' + '),
        homeClub: _homeClub.text,
        awayClub: _awayClub.text,
      ),
    );
    if (saved == true && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => UnsavedChanges(
    dirty: _dirty,
    child: AppScaffold(
      title: 'Match Setup',
      subtitle: widget.competition.summary,
      footer: PageActions(
        onNext: _valid && !widget.competition.finished ? _next : null,
      ),
      children: [
        const SectionTitle("Today's players"),
        ChoiceCard(
          title: _sides.whereType<String>().join(' · '),
          subtitle:
              'Selected ${_sides.whereType<String>().length} of ${widget.competition.players.length} available',
        ),
        if (widget.competition.teamSize == 2) ...[
          const SectionTitle('Team assignment'),
          ChoiceCard(
            title: 'Manual',
            subtitle: 'Choose each side',
            selected: _manual,
            onTap: () => setState(() {
              _manual = true;
              _dirty = true;
            }),
          ),
          ChoiceCard(
            title: 'Random',
            subtitle: 'Shuffle selected players',
            selected: !_manual,
            onTap: () => setState(() {
              _manual = false;
              _sides.shuffle();
              _dirty = true;
            }),
          ),
        ],
        for (var index = 0; index < _sides.length; index++)
          DropdownButtonFormField<String>(
            key: ValueKey('$index-${_sides[index]}'),
            initialValue: _sides[index],
            decoration: InputDecoration(
              labelText:
                  '${index < widget.competition.teamSize ? 'Home' : 'Away'} • Player ${index % widget.competition.teamSize + 1}',
            ),
            items: [
              for (final name in widget.competition.players)
                DropdownMenuItem(value: name, child: Text(name)),
            ],
            onChanged: (value) => setState(() {
              _sides[index] = value;
              _dirty = true;
            }),
          ),
        if (!_valid)
          const InfoPanel('Select a different player for each position.'),
        if (widget.competition.game == 'Football') ...[
          TextField(
            controller: _homeClub,
            decoration: const InputDecoration(
              labelText: 'Home club (optional)',
            ),
            onChanged: (_) => setState(() => _dirty = true),
          ),
          TextField(
            controller: _awayClub,
            decoration: const InputDecoration(
              labelText: 'Away club (optional)',
            ),
            onChanged: (_) => setState(() => _dirty = true),
          ),
        ],
        if (widget.competition.freePlay)
          const InfoPanel(
            'Players must be different. No fixed match schedule.',
          ),
      ],
    ),
  );
}

class MatchResultScreen extends StatefulWidget {
  const MatchResultScreen({
    super.key,
    required this.competition,
    required this.session,
    required this.home,
    required this.away,
    this.homeClub = '',
    this.awayClub = '',
    this.editIndex,
  });
  final CompetitionPreview competition;
  final PreviewSession session;
  final String home;
  final String away;
  final String homeClub;
  final String awayClub;
  final int? editIndex;
  @override
  State<MatchResultScreen> createState() => _MatchResultScreenState();
}

class _MatchResultScreenState extends State<MatchResultScreen> {
  final _form = GlobalKey<FormState>();
  final _homeScore = TextEditingController();
  final _awayScore = TextEditingController();
  String? _winner;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    if (widget.editIndex != null) {
      final match = widget.competition.matches[widget.editIndex!];
      if (widget.competition.winnerOnly) {
        _winner = match.result.replaceFirst('Winner: ', '');
      } else {
        final scores = match.result.split('–');
        if (scores.length == 2) {
          _homeScore.text = scores[0];
          _awayScore.text = scores[1];
        }
      }
    }
  }

  @override
  void dispose() {
    _homeScore.dispose();
    _awayScore.dispose();
    super.dispose();
  }

  void _save() {
    if (widget.competition.finished) return;
    if (!(_form.currentState?.validate() ?? true)) return;
    if (widget.competition.winnerOnly && _winner == null) return;
    if (widget.competition.game == 'Basketball' &&
        _homeScore.text == _awayScore.text) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Basketball cannot end in a draw.')),
      );
      return;
    }
    final match = MatchPreview(
      home: widget.home,
      away: widget.away,
      result: widget.competition.winnerOnly
          ? 'Winner: $_winner'
          : '${_homeScore.text}–${_awayScore.text}',
      homeClub: widget.homeClub,
      awayClub: widget.awayClub,
    );
    if (widget.editIndex == null) {
      widget.competition.matches.insert(0, match);
    } else {
      widget.competition.matches[widget.editIndex!] = match;
    }
    widget.session.refresh();
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => UnsavedChanges(
    dirty: _dirty,
    child: AppScaffold(
      title: 'Match Result',
      subtitle: widget.competition.summary,
      footer: PageActions(
        label: 'Save Match',
        onNext:
            widget.competition.finished ||
                (widget.competition.winnerOnly && _winner == null)
            ? null
            : _save,
      ),
      children: [
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.competition.winnerOnly) ...[
                const SectionTitle('Who won?'),
                for (final side in [widget.home, widget.away])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: ChoiceCard(
                      title: side,
                      subtitle: _winner == side ? 'Winner' : 'Select winner',
                      selected: _winner == side,
                      onTap: () => setState(() {
                        _winner = side;
                        _dirty = true;
                      }),
                    ),
                  ),
              ] else
                AppCard(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _score(
                          'HOME',
                          widget.home,
                          widget.homeClub,
                          _homeScore,
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.fromLTRB(12, 96, 12, 0),
                        child: Text('–'),
                      ),
                      Expanded(
                        child: _score(
                          'AWAY',
                          widget.away,
                          widget.awayClub,
                          _awayScore,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        InfoPanel(
          widget.competition.winnerOnly
              ? 'Only the winner is saved. No numeric score required.'
              : widget.competition.game == 'Basketball'
              ? 'No draws. Record points scored and the match result.'
              : 'Match statistics apply only to the selected participants.',
        ),
      ],
    ),
  );

  Widget _score(
    String label,
    String name,
    String club,
    TextEditingController controller,
  ) => Column(
    children: [
      Text(label, style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 16),
      Text(
        name,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      if (club.isNotEmpty) Text(club),
      const SizedBox(height: 24),
      TextFormField(
        controller: controller,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.headlineMedium,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: '$label score'),
        onChanged: (_) => setState(() => _dirty = true),
        validator: (value) =>
            int.tryParse(value ?? '') == null ? 'Enter score' : null,
      ),
    ],
  );
}

class MatchHistoryContent extends StatefulWidget {
  const MatchHistoryContent({
    super.key,
    required this.competition,
    required this.session,
    required this.onSaved,
  });
  final CompetitionPreview competition;
  final PreviewSession session;
  final VoidCallback onSaved;
  @override
  State<MatchHistoryContent> createState() => _MatchHistoryContentState();
}

class _MatchHistoryContentState extends State<MatchHistoryContent> {
  int? _selected;

  Future<void> _edit(MatchPreview match, int index) async {
    final saved = await AppNavigation.open<bool>(
      context,
      MatchResultScreen(
        competition: widget.competition,
        session: widget.session,
        home: match.home,
        away: match.away,
        homeClub: match.homeClub,
        awayClub: match.awayClub,
        editIndex: index,
      ),
    );
    if (saved == true && mounted) widget.onSaved();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.competition.matches.isEmpty)
        const InfoPanel('No recorded matches.'),
      for (var index = 0; index < widget.competition.matches.length; index++)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: MatchCard(
            match: widget.competition.matches[index],
            selected: _selected == index,
            onTap: () => setState(() => _selected = index),
          ),
        ),
      if (_selected != null &&
          _selected! < widget.competition.matches.length) ...[
        const SectionTitle('Selected match details'),
        const SizedBox(height: 12),
        MatchCard(match: widget.competition.matches[_selected!]),
        const SizedBox(height: 16),
        if (!widget.competition.finished)
          AppButton(
            label: 'Edit Result',
            outlined: true,
            onPressed: () =>
                _edit(widget.competition.matches[_selected!], _selected!),
          ),
      ],
    ],
  );
}
