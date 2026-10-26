import 'package:flutter/material.dart';

import '../../app/theme/theme_controller.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_scaffold.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.themeController});
  final ThemeController themeController;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: themeController,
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
            selected: themeController.mode == option.key,
            onTap: () => themeController.select(option.key),
          ),
        const SectionTitle('Language'),
        const ChoiceCard(title: 'Language', subtitle: 'English / Türkçe'),
      ],
    ),
  );
}
