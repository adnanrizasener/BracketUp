import 'package:flutter/material.dart';

import '../../features/competition/presentation/preview_session.dart';
import 'app_scaffold.dart';

class GameCard extends StatelessWidget {
  const GameCard({
    super.key,
    required this.name,
    required this.description,
    required this.selected,
    required this.onTap,
  });
  final String name;
  final String description;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ChoiceCard(
    title: name,
    subtitle: description,
    selected: selected,
    onTap: onTap,
  );
}

class MatchCard extends StatelessWidget {
  const MatchCard({
    super.key,
    required this.match,
    this.onTap,
    this.selected = false,
  });
  final MatchPreview match;
  final VoidCallback? onTap;
  final bool selected;
  @override
  Widget build(BuildContext context) => ChoiceCard(
    title: match.status == 'bye'
        ? match.home
        : '${match.home} vs ${match.away}',
    subtitle: match.fixture
        ? 'Round ${match.roundNumber} - ${match.status}'
        : _matchDate(match.date),
    onTap: onTap,
    selected: selected ? true : null,
    trailing: Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Text(
        match.result,
        style: TextStyle(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class PlayerTile extends StatelessWidget {
  const PlayerTile({super.key, required this.name, this.onTap, this.onRemove});
  final String name;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  @override
  Widget build(BuildContext context) => ChoiceCard(
    title: name,
    onTap: onTap,
    trailing: onRemove == null
        ? null
        : IconButton(
            tooltip: 'Remove $name',
            onPressed: onRemove,
            icon: const Icon(Icons.close),
          ),
  );
}

Future<String?> askPlayerName(
  BuildContext context,
  List<String> existing,
) async {
  final controller = TextEditingController();
  final formKey = GlobalKey<FormState>();
  final value = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Add Player'),
      content: Form(
        key: formKey,
        child: TextFormField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(labelText: 'Player name'),
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return 'Enter a player name';
            }
            if (existing.any(
              (name) => name.toLowerCase() == value.trim().toLowerCase(),
            )) {
              return 'Player already added';
            }
            return null;
          },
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
              Navigator.pop(context, controller.text.trim());
            }
          },
          child: const Text('Add'),
        ),
      ],
    ),
  );
  // The dialog route finishes its exit animation before its fields are disposed.
  await Future<void>.delayed(const Duration(milliseconds: 300));
  controller.dispose();
  return value;
}

String _matchDate(String value) {
  final date = DateTime.tryParse(value)?.toLocal();
  if (date == null) return value;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}
