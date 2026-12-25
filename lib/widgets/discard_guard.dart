import 'package:flutter/material.dart';

/// Пита, преди връщане назад да изхвърли незаписани промени.
class DiscardGuard extends StatelessWidget {
  final bool dirty;
  final Widget child;

  const DiscardGuard({super.key, required this.dirty, required this.child});

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final discard = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Незаписани промени'),
            content: const Text('Ако излезете, въведеното ще се загуби.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Излез без запис'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Остани'),
              ),
            ],
          ),
        );
        if (discard == true && context.mounted) Navigator.pop(context);
      },
      child: child,
    );
  }
}
