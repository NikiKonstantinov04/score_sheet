import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';

/// Пита, преди връщане назад или затваряне на прозореца да изхвърли
/// незаписани промени.
class DiscardGuard extends StatefulWidget {
  final bool dirty;
  final Widget child;

  const DiscardGuard({super.key, required this.dirty, required this.child});

  @override
  State<DiscardGuard> createState() => _DiscardGuardState();
}

class _DiscardGuardState extends State<DiscardGuard> {
  // Екраните се отварят един върху друг (борд, анонси, карти).
  static final _open = <_DiscardGuardState>[];
  static _DiscardGuardState? _asking; // чий въпрос е на екрана

  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _open.add(this);
    // Затварянето на прозореца на Windows с X идва оттук.
    _listener = AppLifecycleListener(onExitRequested: _onExitRequested);
  }

  @override
  void dispose() {
    _listener.dispose();
    _open.remove(this);
    if (_asking == this) _asking = null;
    super.dispose();
  }

  /// Flutter пита всички екрани; отговаря само най-горният с промени, за да
  /// има един въпрос.
  Future<AppExitResponse> _onExitRequested() async {
    if (!widget.dirty || _open.lastWhere((g) => g.widget.dirty) != this) {
      return AppExitResponse.exit;
    }
    return await _confirmDiscard()
        ? AppExitResponse.exit
        : AppExitResponse.cancel;
  }

  Future<bool> _confirmDiscard() async {
    if (_asking != null) return false;
    _asking = this;
    try {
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
      return discard ?? false;
    } finally {
      if (_asking == this) _asking = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !widget.dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final discard = await _confirmDiscard();
        if (discard && context.mounted) Navigator.pop(context);
      },
      child: widget.child,
    );
  }
}
