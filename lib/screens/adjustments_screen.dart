import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../widgets/discard_guard.dart';
import '../widgets/game_colors.dart';

/// Служебните резултати на отборен мач: присъдени бордове и корекции във VP.
/// Връща новите при запис и null при отказ.
class AdjustmentsScreen extends StatefulWidget {
  final TeamAdjustments initial;

  const AdjustmentsScreen({super.key, required this.initial});

  @override
  State<AdjustmentsScreen> createState() => _AdjustmentsScreenState();
}

class _AdjustmentsScreenState extends State<AdjustmentsScreen> {
  late final _imps = Map.of(widget.initial.imps);
  late final _vpA = _VpInput(widget.initial.vpA);
  late final _vpB = _VpInput(widget.initial.vpB);
  late final String _saved;

  /// Всичко въведено – за да се познае дали има незаписани промени.
  String get _snapshot => [
    for (final board in _boards) '$board:${_imps[board]}',
    _vpA,
    _vpB,
  ].join('|');

  List<int> get _boards => _imps.keys.toList()..sort();

  @override
  void initState() {
    super.initState();
    _saved = _snapshot;
  }

  @override
  void dispose() {
    _vpA.controller.dispose();
    _vpB.controller.dispose();
    super.dispose();
  }

  void _save() {
    final vpA = _vpA.value;
    final vpB = _vpB.value;
    if (vpA == null || vpB == null) return; // грешката е под полето
    Navigator.pop(
      context,
      TeamAdjustments(imps: Map.unmodifiable(_imps), vpA: vpA, vpB: vpB),
    );
  }

  Future<void> _editBoard([int? board]) async {
    final result = await showDialog<(int, int)>(
      context: context,
      builder: (context) => _BoardDialog(board: board, imps: _imps),
    );
    if (result == null) return;
    setState(() {
      _imps.remove(board);
      _imps[result.$1] = result.$2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return DiscardGuard(
      dirty: _snapshot != _saved,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Служебни резултати'),
          centerTitle: true,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text('Присъдени бордове', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    'Заместват изиграното и важат и за борд, който липсва на '
                    'някоя маса.',
                    style: muted,
                  ),
                  const SizedBox(height: 8),
                  for (final board in _boards) _buildBoard(board),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _editBoard,
                      icon: const Icon(Icons.add),
                      label: const Text('Присъди борд'),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text('Корекция във VP', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text('Другият отбор не получава разликата.', style: muted),
                  const SizedBox(height: 12),
                  _buildVp('Отбор A', _vpA),
                  const SizedBox(height: 12),
                  _buildVp('Отбор B', _vpB),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _save,
              child: const Text('ЗАПАЗИ'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBoard(int board) {
    final imps = _imps[board]!;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 2),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        key: ValueKey('award_$board'),
        title: Text('Борд $board'),
        subtitle: Text(
          'Отбор A ${signedText(imps)}, отбор B ${signedText(-imps)} IMP',
        ),
        onTap: () => _editBoard(board),
        trailing: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Махни служебния резултат',
          onPressed: () => setState(() => _imps.remove(board)),
        ),
      ),
    );
  }

  /// Знакът е с бутони, защото някои цифрови клавиатури нямат минус.
  Widget _buildVp(String team, _VpInput input) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 12,
    children: [
      SegmentedButton<bool>(
        key: ValueKey('vp_sign_$team'),
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: true, label: Text('−')),
          ButtonSegment(value: false, label: Text('+')),
        ],
        selected: {input.negative},
        onSelectionChanged: (selection) =>
            setState(() => input.negative = selection.single),
      ),
      Expanded(
        child: TextField(
          key: ValueKey('vp_$team'),
          controller: input.controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
            LengthLimitingTextInputFormatter(5),
          ],
          decoration: InputDecoration(
            labelText: '$team, VP',
            hintText: '0',
            isDense: true,
            errorText: input.value == null
                ? 'От 0 до ${TeamAdjustments.maxVp.toInt()}'
                : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
      ),
    ],
  );
}

/// Въведената корекция на един отбор: знак и число.
class _VpInput {
  /// Корекцията почти винаги е наказание.
  bool negative;
  final TextEditingController controller;

  _VpInput(double value)
    : negative = value <= 0,
      controller = TextEditingController(text: _text(value.abs()));

  static String _text(double value) => value == 0
      ? ''
      : value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  /// null при невъзможно число; празното поле е 0.
  double? get value {
    final text = controller.text.replaceAll(',', '.');
    final number = text.isEmpty ? 0.0 : double.tryParse(text);
    if (number == null || number > TeamAdjustments.maxVp) return null;
    return number == 0
        ? 0
        : negative
        ? -number
        : number;
  }

  // За сравнение: знакът пред празно поле не е промяна.
  @override
  String toString() => '${value ?? controller.text}';
}

/// Присъденият резултат на един борд; връща номера и IMP за отбор A.
class _BoardDialog extends StatefulWidget {
  final int? board; // null = нов
  final Map<int, int> imps; // вече присъдените

  const _BoardDialog({required this.board, required this.imps});

  @override
  State<_BoardDialog> createState() => _BoardDialogState();
}

class _BoardDialogState extends State<_BoardDialog> {
  late final int _old = widget.imps[widget.board] ?? 0;
  late bool _forA = _old >= 0;
  late final _board = TextEditingController(
    text: widget.board?.toString() ?? '',
  );
  late final _imps = TextEditingController(
    text: widget.board == null ? '' : '${_old.abs()}',
  );
  bool _submitted = false; // грешките се показват след първия опит

  @override
  void dispose() {
    _board.dispose();
    _imps.dispose();
    super.dispose();
  }

  String? get _boardError {
    final number = int.tryParse(_board.text);
    if (number == null || number < 1 || number > Board.maxNumber) {
      return '1–${Board.maxNumber}';
    }
    return number != widget.board && widget.imps.containsKey(number)
        ? 'Вече е присъден'
        : null;
  }

  String? get _impsError {
    final imps = int.tryParse(_imps.text);
    return imps == null || imps > TeamAdjustments.maxImps
        ? '0–${TeamAdjustments.maxImps}'
        : null;
  }

  void _submit() {
    if (_boardError != null || _impsError != null) {
      setState(() => _submitted = true);
      return;
    }
    final imps = int.parse(_imps.text);
    Navigator.pop(context, (int.parse(_board.text), _forA ? imps : -imps));
  }

  Widget _field(
    String label,
    TextEditingController controller,
    String? error, {
    bool autofocus = false,
  }) => Expanded(
    child: TextField(
      key: ValueKey('award_$label'),
      controller: controller,
      autofocus: autofocus,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(3),
      ],
      decoration: InputDecoration(
        labelText: label,
        errorText: _submitted ? error : null,
        errorMaxLines: 2,
      ),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _submit(),
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Присъден резултат'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            _field(
              'Борд',
              _board,
              _boardError,
              autofocus: widget.board == null,
            ),
            _field('IMP', _imps, _impsError),
          ],
        ),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: true, label: Text('За A')),
            ButtonSegment(value: false, label: Text('За B')),
          ],
          selected: {_forA},
          onSelectionChanged: (selection) =>
              setState(() => _forA = selection.single),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отказ'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Присъди')),
    ],
  );
}
