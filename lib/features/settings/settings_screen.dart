import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/theme/theme_controller.dart';
import '../../data/tournament_repository.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_scaffold.dart';
import '../competition/presentation/preview_session.dart';
import 'backup_files.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.themeController,
    this.session,
    this.files = const BackupFiles(),
  });
  final ThemeController themeController;

  /// Backups are offered when the session stores competitions.
  final PreviewSession? session;
  final BackupFiles files;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // Busy blocks a second export/import; progress is only shown while the
  // database works, not while a dialog waits for the user.
  bool _busy = false;
  bool _working = false;

  Future<T> _storage<T>(Future<T> work) async {
    setState(() => _working = true);
    try {
      return await work;
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() => _run(() async {
    final now = DateTime.now();
    final date =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    try {
      final json = await _storage(widget.session!.exportBackup());
      final saved = await widget.files.save(
        'bracketup-backup-$date.json',
        utf8.encode(json),
      );
      if (saved) _message(kIsWeb ? 'Backup downloaded.' : 'Backup saved.');
    } catch (_) {
      _message('Could not create the backup. Please try again.');
    }
  });

  Future<void> _import() => _run(() async {
    final session = widget.session!;
    final TournamentBackup backup;
    try {
      final bytes = await widget.files.open();
      if (bytes == null) return;
      backup = TournamentBackup.parse(utf8.decode(bytes));
    } on BackupFormatException catch (error) {
      return _message(error.message);
    } on FormatException {
      return _message('This file is not a BracketUp backup.');
    } catch (_) {
      return _message('Could not open the file. Please try again.');
    }
    if (backup.tournaments.isEmpty) {
      return _message('The backup contains no competitions.');
    }
    final conflicts = session.backupConflicts(backup);
    final choices = <int, BackupConflictChoice>{};
    BackupConflictChoice? forAll;
    for (var i = 0; i < conflicts.length; i++) {
      final index = conflicts[i];
      var choice = forAll;
      if (choice == null) {
        if (!mounted) return;
        final answer = await _askConflict(
          backup.tournaments[index],
          remaining: conflicts.length - i - 1,
        );
        // Dismissing the dialog cancels the whole import.
        if (answer == null) return _message('Import cancelled.');
        choice = answer.$1;
        if (answer.$2) forAll = choice;
      }
      choices[index] = choice;
    }
    try {
      final result = await _storage(session.importBackup(backup, choices));
      _message(
        [
          'Imported ${result.imported} '
              '${result.imported == 1 ? 'competition' : 'competitions'}',
          if (result.replaced > 0) 'replaced ${result.replaced}',
          if (result.skipped > 0) 'skipped ${result.skipped}',
        ].join(', '),
      );
    } on TournamentStorageException catch (error) {
      _message(
        error.cause is BackupFormatException
            ? '${error.cause} Nothing was changed.'
            : 'Could not import the backup. Nothing was changed.',
      );
    }
  });

  Future<(BackupConflictChoice, bool)?> _askConflict(
    BackupTournament tournament, {
    required int remaining,
  }) {
    var applyToAll = false;
    return showDialog<(BackupConflictChoice, bool)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          void choose(BackupConflictChoice choice) =>
              Navigator.pop(context, (choice, applyToAll));
          return AlertDialog(
            title: Text('"${tournament.name}" already exists'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${tournament.game} • ${tournament.format}. '
                  'Skip it, keep both (the backup copy is renamed), or '
                  'replace the competition on this device with the backup copy.',
                ),
                if (remaining > 0)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: applyToAll,
                    onChanged: (value) =>
                        setDialogState(() => applyToAll = value ?? false),
                    title: Text(
                      'Apply to the other $remaining '
                      '${remaining == 1 ? 'conflict' : 'conflicts'}',
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel import'),
              ),
              TextButton(
                onPressed: () => choose(BackupConflictChoice.skip),
                child: const Text('Skip'),
              ),
              TextButton(
                onPressed: () => choose(BackupConflictChoice.keepBoth),
                child: const Text('Keep both'),
              ),
              TextButton(
                onPressed: () => choose(BackupConflictChoice.replace),
                child: const Text('Replace'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.themeController,
    builder: (context, child) => AppScaffold(
      title: 'App Settings',
      footer: AppButton(
        label: 'Back',
        outlined: true,
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      children: [
        const SectionTitle('Appearance'),
        for (final option in const {
          ThemeMode.system: 'System theme',
          ThemeMode.light: 'Light mode',
          ThemeMode.dark: 'Dark mode',
        }.entries)
          ChoiceCard(
            title: option.value,
            subtitle: 'Theme preference',
            selected: widget.themeController.mode == option.key,
            onTap: () => widget.themeController.select(option.key),
          ),
        const SectionTitle('Language'),
        const ChoiceCard(title: 'Language', subtitle: 'English / Türkçe'),
        if (widget.session?.repository != null) ...[
          const SectionTitle('Backup'),
          ChoiceCard(
            title: 'Export backup',
            subtitle: 'Save every competition to a JSON file',
            onTap: _busy ? null : _export,
          ),
          ChoiceCard(
            title: 'Import backup',
            subtitle:
                'Add competitions from a backup file. Existing data is kept; '
                'you choose what happens to duplicates.',
            onTap: _busy ? null : _import,
          ),
          if (_working) const LinearProgressIndicator(),
        ],
      ],
    ),
  );
}
