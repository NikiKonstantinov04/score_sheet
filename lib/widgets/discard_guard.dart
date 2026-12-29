import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';

enum _Answer { stay, discard, save }

/// Пита, преди връщане назад или затваряне на прозореца да изхвърли
/// незаписани промени.
class DiscardGuard extends StatefulWidget {
  final bool dirty;

  /// Записва промените и връща дали е успяло; без него въпросът е само дали
  /// да се изхвърлят.
  final Future<bool> Function()? onSave;
  final Widget child;

  const DiscardGuard({
    super.key,
    required this.dirty,
    this.onSave,
    required this.child,
  });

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
    return await _confirmLeave()
        ? AppExitResponse.exit
        : AppExitResponse.cancel;
  }

  /// Връща true, ако може да се излезе: промените са записани или отказани.
  Future<bool> _confirmLeave() async {
    if (_asking != null) return false;
    _asking = this;
    try {
      final onSave = widget.onSave;
      final answer = await showDialog<_Answer>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Незаписани промени'),
          content: const Text('Ако излезете, въведеното ще се загуби.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, _Answer.discard),
              child: const Text('Излез без запис'),
            ),
            if (onSave == null)
              FilledButton(
                onPressed: () => Navigator.pop(context, _Answer.stay),
                child: const Text('Остани'),
              )
            else ...[
              TextButton(
                onPressed: () => Navigator.pop(context, _Answer.stay),
                child: const Text('Остани'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, _Answer.save),
                child: const Text('Запази'),
              ),
            ],
          ],
        ),
      );
      return switch (answer) {
        _Answer.discard => true,
        _Answer.save => await onSave!(),
        _Answer.stay || null => false,
      };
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
        final leave = await _confirmLeave();
        if (leave && context.mounted) Navigator.pop(context);
      },
      child: widget.child,
    );
  }
}
