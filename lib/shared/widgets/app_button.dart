import 'package:flutter/material.dart';

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    this.onPressed,
    this.outlined = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool outlined;

  @override
  Widget build(BuildContext context) => outlined
      ? OutlinedButton(
          onPressed: onPressed,
          child: Text(label, textAlign: TextAlign.center),
        )
      : FilledButton(
          onPressed: onPressed,
          child: Text(label, textAlign: TextAlign.center),
        );
}
