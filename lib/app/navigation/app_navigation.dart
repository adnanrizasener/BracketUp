import 'package:flutter/material.dart';

abstract final class AppNavigation {
  static const duration = Duration(milliseconds: 280);

  static Route<T> route<T>(Widget page, {String? name}) => PageRouteBuilder<T>(
    settings: RouteSettings(name: name),
    transitionDuration: duration,
    reverseTransitionDuration: duration,
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curve = CurvedAnimation(parent: animation, curve: Curves.easeInOut);
      return SlideTransition(
        position: Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(curve),
        child: SlideTransition(
          position: Tween(
            begin: Offset.zero,
            end: const Offset(-1, 0),
          ).animate(secondaryAnimation),
          child: child,
        ),
      );
    },
  );

  static Future<T?> open<T>(
    BuildContext context,
    Widget page, {
    String? name,
  }) => Navigator.of(context).push<T>(route<T>(page, name: name));
}

Future<bool> confirmDiscard(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your unsaved changes will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    ) ??
    false;

/// Uses the same confirmation for the toolbar and Android system back action.
class UnsavedChanges extends StatefulWidget {
  const UnsavedChanges({super.key, required this.dirty, required this.child});
  final bool dirty;
  final Widget child;

  @override
  State<UnsavedChanges> createState() => _UnsavedChangesState();
}

class _UnsavedChangesState extends State<UnsavedChanges> {
  bool _asking = false;

  Future<void> _back() async {
    if (_asking) return;
    _asking = true;
    final discard = await confirmDiscard(context);
    _asking = false;
    if (discard && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !widget.dirty,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) _back();
    },
    child: widget.child,
  );
}
