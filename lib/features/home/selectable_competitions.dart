import 'package:flutter/material.dart';

import '../../shared/widgets/app_scaffold.dart';
import '../competition/presentation/preview_session.dart';

class SelectableCompetitions extends StatefulWidget {
  const SelectableCompetitions({
    super.key,
    required this.session,
    required this.archived,
    required this.subtitle,
    required this.onOpen,
    required this.builder,
  });

  final PreviewSession session;
  final bool archived;
  final String Function(CompetitionPreview) subtitle;
  final void Function(BuildContext, CompetitionPreview) onOpen;
  final Widget Function(
    BuildContext context,
    List<ChoiceCard> cards,
    Widget deleteButton,
    bool deleting,
  )
  builder;

  @override
  State<SelectableCompetitions> createState() => _SelectableCompetitionsState();
}

class _SelectableCompetitionsState extends State<SelectableCompetitions> {
  int? _selectedId;
  bool _deleting = false;

  void _toggleSelection(int id) {
    setState(() => _selectedId = _selectedId == id ? null : id);
  }

  Future<void> _delete(CompetitionPreview competition) async {
    if (_deleting) return;
    setState(() => _deleting = true);
    try {
      final archived = widget.archived;
      final name = competition.name;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            archived ? 'Delete Archived Competition?' : 'Delete Competition?',
          ),
          content: Text(
            archived
                ? 'Are you sure you want to permanently delete "$name"? '
                      'All associated players, matches, fixtures, rounds, standings, '
                      'and final results will be deleted. This action cannot be undone.'
                : 'Are you sure you want to delete "$name"? '
                      'All associated players, matches, fixtures, rounds, and results '
                      'will be permanently deleted. This action cannot be undone.',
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
      if (confirmed != true || !mounted) return;
      final id = competition.id!;
      if (archived) {
        await widget.session.deleteArchivedCompetition(id);
      } else {
        await widget.session.deleteCompetition(id);
      }
      if (!mounted) return;
      setState(() => _selectedId = null);
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Competition deleted.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not delete competition. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return ListenableBuilder(
      listenable: session,
      builder: (context, child) {
        final competitions = session.competitions.where(
          (item) => item.finished == widget.archived,
        );
        final selected = competitions
            .where((item) => item.id != null && item.id == _selectedId)
            .firstOrNull;
        final canSelect =
            session.repository != null &&
            !session.loading &&
            session.loadError == null &&
            !_deleting;
        final cards = [
          for (final competition in competitions)
            _card(context, competition, selected, canSelect),
        ];
        return widget.builder(
          context,
          cards,
          TextButton.icon(
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete'),
            onPressed: canSelect && selected != null
                ? () => _delete(selected)
                : null,
          ),
          _deleting,
        );
      },
    );
  }

  ChoiceCard _card(
    BuildContext context,
    CompetitionPreview competition,
    CompetitionPreview? selected,
    bool canSelect,
  ) {
    final id = competition.id;
    final isSelected = identical(competition, selected);
    return ChoiceCard(
      title: competition.name,
      subtitle: widget.subtitle(competition),
      selected: isSelected ? true : null,
      trailing: widget.session.repository != null && id != null
          ? IconButton(
              tooltip: isSelected
                  ? 'Deselect ${competition.name}'
                  : 'Select ${competition.name}',
              isSelected: isSelected,
              selectedIcon: const Icon(Icons.check_circle),
              icon: const Icon(Icons.radio_button_unchecked),
              onPressed: canSelect ? () => _toggleSelection(id) : null,
            )
          : null,
      onTap: _deleting
          ? null
          : () {
              if (selected != null && id != null) {
                if (canSelect) _toggleSelection(id);
                return;
              }
              widget.onOpen(context, competition);
            },
    );
  }
}
