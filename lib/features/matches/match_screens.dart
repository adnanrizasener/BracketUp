import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/navigation/app_navigation.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../../shared/widgets/competition_widgets.dart';
import '../competition/presentation/preview_session.dart';
import '../../data/tournament_repository.dart';

String _matchFailure(Object error) {
  final cause = error is TournamentStorageException ? error.cause : error;
  if (cause is StateError) return cause.message;
  if (cause is ArgumentError) return '${cause.message}';
  return 'Could not save changes. Please try again.';
}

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
  bool _opening = false;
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
    if (_opening) return;
    setState(() => _opening = true);
    final size = widget.competition.teamSize;
    final saved = await AppNavigation.open<bool>(
      context,
      MatchResultScreen(
        competition: widget.competition,
        session: widget.session,
        home: _sides.take(size).join(' + '),
        away: _sides.skip(size).join(' + '),
        homePlayerIds: widget.competition.playerRecords.isEmpty
            ? const []
            : widget.competition.playerIds(
                _sides.take(size).cast<String>().toList(),
              ),
        awayPlayerIds: widget.competition.playerRecords.isEmpty
            ? const []
            : widget.competition.playerIds(
                _sides.skip(size).cast<String>().toList(),
              ),
        homeClub: _homeClub.text,
        awayClub: _awayClub.text,
      ),
    );
    if (mounted) setState(() => _opening = false);
    if (saved == true && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => UnsavedChanges(
    dirty: _dirty,
    child: AppScaffold(
      title: 'Match Setup',
      subtitle: widget.competition.summary,
      footer: PageActions(
        onNext: !_opening && _valid && !widget.competition.finished
            ? _next
            : null,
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
    this.editMatch,
    this.homePlayerIds = const [],
    this.awayPlayerIds = const [],
  });
  final CompetitionPreview competition;
  final PreviewSession session;
  final String home;
  final String away;
  final String homeClub;
  final String awayClub;
  final MatchPreview? editMatch;
  final List<int> homePlayerIds;
  final List<int> awayPlayerIds;
  @override
  State<MatchResultScreen> createState() => _MatchResultScreenState();
}

class _MatchResultScreenState extends State<MatchResultScreen> {
  final _form = GlobalKey<FormState>();
  final _homeScore = TextEditingController();
  final _awayScore = TextEditingController();
  int? _winnerSide;
  bool _saving = false;
  bool _saved = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    if (widget.editMatch != null) {
      final match = widget.editMatch!;
      if (widget.competition.winnerOnly) {
        _winnerSide = match.winnerSide;
        if (_winnerSide == null && match.result.startsWith('Winner: ')) {
          _winnerSide = match.result == 'Winner: ${widget.home}' ? 0 : 1;
        }
      } else if (match.homeScore != null && match.awayScore != null) {
        _homeScore.text = '${match.homeScore}';
        _awayScore.text = '${match.awayScore}';
      } else {
        final scores = match.result.split('\u2013');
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

  Future<void> _save() async {
    if (_saving || _saved || widget.competition.finished) return;
    if (!(_form.currentState?.validate() ?? true)) return;
    if (widget.competition.winnerOnly && _winnerSide == null) return;
    if (widget.competition.game == 'Basketball' &&
        !widget.competition.winnerOnly &&
        int.tryParse(_homeScore.text) == int.tryParse(_awayScore.text)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Basketball cannot end in a draw.')),
      );
      return;
    }
    final match = MatchPreview(
      id: widget.editMatch?.id,
      home: widget.home,
      away: widget.away,
      homePlayerIds: widget.homePlayerIds,
      awayPlayerIds: widget.awayPlayerIds,
      homeScore: widget.competition.winnerOnly
          ? null
          : int.parse(_homeScore.text),
      awayScore: widget.competition.winnerOnly
          ? null
          : int.parse(_awayScore.text),
      winnerSide: widget.competition.winnerOnly ? _winnerSide : null,
      date: widget.editMatch == null || widget.editMatch!.date.isEmpty
          ? DateTime.now().toUtc().toIso8601String()
          : widget.editMatch!.date,
      homeClub: widget.homeClub,
      awayClub: widget.awayClub,
    );
    setState(() => _saving = true);
    try {
      await widget.session.saveMatch(
        widget.competition,
        match,
        previous: widget.editMatch,
      );
      _saved = true;
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_matchFailure(error))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
            _saving ||
                _saved ||
                widget.competition.finished ||
                (widget.competition.winnerOnly && _winnerSide == null)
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
                for (var side = 0; side < 2; side++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: ChoiceCard(
                      title: side == 0 ? widget.home : widget.away,
                      subtitle: _winnerSide == side
                          ? 'Winner'
                          : 'Select winner',
                      selected: _winnerSide == side,
                      onTap: () => setState(() {
                        _winnerSide = side;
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
            int.tryParse(value ?? '') == null || int.parse(value!) < 0
            ? 'Enter score'
            : null,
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

  bool _working = false;
  Future<void> _fixtures({bool advance = false}) async {
    if (_working) return;
    if (!advance) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Generate fixtures?'),
          content: Text(
            'Each team plays in roster order. For 2v2, consecutive players form fixed teams. The roster and fixture assignments will be locked.\n\n${widget.competition.players.join(', ')}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Generate'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _working = true);
    try {
      await widget.session.manageFixtures(widget.competition, advance: advance);
      if (mounted) setState(() => _selected = null);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_matchFailure(error))));
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _edit(MatchPreview match) async {
    final saved = await AppNavigation.open<bool>(
      context,
      MatchResultScreen(
        competition: widget.competition,
        session: widget.session,
        home: match.home,
        away: match.away,
        homeClub: match.homeClub,
        awayClub: match.awayClub,
        editMatch: match,
        homePlayerIds: match.homePlayerIds,
        awayPlayerIds: match.awayPlayerIds,
      ),
    );
    if (saved == true && mounted) widget.onSaved();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!widget.competition.finished &&
          !widget.competition.chess &&
          [
            'League',
            'Round Robin',
            'Knockout',
          ].contains(widget.competition.format) &&
          (widget.competition.matches.isEmpty ||
              widget.competition.matches.any((m) => m.fixture))) ...[
        if (widget.competition.matches.isEmpty)
          AppButton(
            label: 'Generate Fixtures',
            outlined: true,
            onPressed: _working ? null : () => _fixtures(),
          )
        else if (widget.competition.format == 'Knockout' &&
            widget.competition.matches.any((m) => m.fixture))
          AppButton(
            label: 'Advance Round',
            outlined: true,
            onPressed: _working ? null : () => _fixtures(advance: true),
          ),
        const SizedBox(height: 12),
      ],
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
        if (!widget.competition.finished &&
            widget.competition.matches[_selected!].status != 'bye')
          AppButton(
            label: 'Edit Result',
            outlined: true,
            onPressed: () => _edit(widget.competition.matches[_selected!]),
          ),
        if (!widget.competition.finished &&
            !widget.competition.matches[_selected!].fixture) ...[
          const SizedBox(height: 12),
          AppButton(
            label: 'Delete Match',
            outlined: true,
            onPressed: () async {
              final match = widget.competition.matches[_selected!];
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Delete match?'),
                  content: const Text(
                    'This removes the result and recalculates standings.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              );
              if (confirmed != true) return;
              try {
                await widget.session.deleteMatch(widget.competition, match);
                if (mounted) setState(() => _selected = null);
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Could not delete match. Please try again.',
                      ),
                    ),
                  );
                }
              }
            },
          ),
        ],
      ],
    ],
  );
}
