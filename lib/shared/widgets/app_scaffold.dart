import 'package:flutter/material.dart';

import 'app_button.dart';
import 'app_card.dart';

class AppScaffold extends StatelessWidget {
  const AppScaffold({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.actions,
    this.footer,
    this.showBack = true,
  });
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final List<Widget>? actions;
  final Widget? footer;
  final bool showBack;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: false,
      leading: showBack
          ? BackButton(onPressed: () => Navigator.of(context).maybePop())
          : null,
      title: Text(title),
      actions: actions,
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            children: [
              if (subtitle != null) ...[
                Text(subtitle!, style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 20),
              ],
              for (final child in children) ...[
                child,
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ),
    ),
    bottomNavigationBar: footer == null
        ? null
        : SafeArea(
            top: false,
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
                  child: footer,
                ),
              ),
            ),
          ),
  );
}

class PageActions extends StatelessWidget {
  const PageActions({
    super.key,
    this.label = 'Next',
    this.onNext,
    this.backLabel = 'Back',
    this.onBack,
  });
  final String label;
  final VoidCallback? onNext;
  final String backLabel;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: AppButton(
          label: backLabel,
          outlined: true,
          onPressed: onBack ?? () => Navigator.of(context).maybePop(),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: AppButton(label: label, onPressed: onNext),
      ),
    ],
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 4),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class InfoPanel extends StatelessWidget {
  const InfoPanel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSecondaryContainer,
      ),
    ),
  );
}

class ChoiceCard extends StatelessWidget {
  const ChoiceCard({
    super.key,
    required this.title,
    this.subtitle,
    this.onTap,
    this.selected,
    this.trailing,
  });
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool? selected;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    selected: selected,
    child: AppCard(
      selected: selected ?? false,
      onTap: onTap,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                if (subtitle != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null)
            trailing!
          else if (selected != null)
            Icon(
              selected! ? Icons.radio_button_checked : Icons.radio_button_off,
              size: 20,
              color: Theme.of(context).colorScheme.primary,
            )
          else if (onTap != null)
            Icon(
              Icons.chevron_right,
              color: Theme.of(context).colorScheme.primary,
            ),
        ],
      ),
    ),
  );
}

class StatCards extends StatelessWidget {
  const StatCards(this.values, {super.key});
  final Map<String, String> values;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final entry in values.entries) ...[
        if (entry.key != values.keys.first) const SizedBox(width: 8),
        Expanded(
          child: AppCard(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 4),
            child: Column(
              children: [
                Text(
                  entry.value,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 12),
                Text(
                  entry.key,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ],
    ],
  );
}

class AppTable extends StatelessWidget {
  const AppTable({super.key, required this.headers, required this.rows});
  final List<String> headers;
  final List<List<String>> rows;
  // Spans the card width: the first column flexes and truncates long names,
  // the remaining columns size to their content so nothing scrolls sideways.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget cell(String text, int column, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
      child: Text(
        text,
        style: style,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        textAlign: column == 0 ? TextAlign.start : TextAlign.end,
      ),
    );
    final divider = BoxDecoration(
      border: Border(bottom: BorderSide(color: theme.dividerColor)),
    );
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Table(
        columnWidths: const {0: FlexColumnWidth()},
        defaultColumnWidth: const IntrinsicColumnWidth(),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: divider,
            children: [
              for (var i = 0; i < headers.length; i++)
                cell(headers[i], i, style: theme.textTheme.titleSmall),
            ],
          ),
          for (final row in rows)
            TableRow(
              decoration: row == rows.last ? null : divider,
              children: [for (var i = 0; i < row.length; i++) cell(row[i], i)],
            ),
        ],
      ),
    );
  }
}
