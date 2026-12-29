import 'dart:math';

import 'package:flutter/material.dart';

/// Менюто с бордовете както на турнир: номерата, а под тях „Предишен“ и
/// „Следващ“.
class BoardPicker extends StatelessWidget {
  final List<int> numbers;
  final int selected;
  final ValueChanged<int> onSelected;

  const BoardPicker({
    super.key,
    required this.numbers,
    required this.selected,
    required this.onSelected,
  });

  static const _gap = 4.0;

  @override
  Widget build(BuildContext context) {
    final index = numbers.indexOf(selected);

    VoidCallback? step(int delta) {
      final next = index + delta;
      return next < 0 || next >= numbers.length
          ? null
          : () => onSelected(numbers[next]);
    }

    return Column(
      spacing: 8,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            // 8 на ред на телефон и 12 на широк екран, както на турнирите.
            final columns = constraints.maxWidth >= 480 ? 12 : 8;
            final width = min(
              48.0,
              ((constraints.maxWidth + _gap) / columns - _gap).floorToDouble(),
            );
            return Wrap(
              spacing: _gap,
              runSpacing: _gap,
              alignment: WrapAlignment.center,
              children: [
                for (final number in numbers)
                  _buildNumber(context, number, width),
              ],
            );
          },
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Row(
            spacing: 8,
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: step(-1),
                  icon: const Icon(Icons.chevron_left),
                  label: const Text('Предишен'),
                ),
              ),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: step(1),
                  icon: const Icon(Icons.chevron_right),
                  iconAlignment: IconAlignment.end,
                  label: const Text('Следващ'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNumber(BuildContext context, int number, double width) {
    final colors = Theme.of(context).colorScheme;
    final isSelected = number == selected;
    return Semantics(
      button: true,
      selected: isSelected,
      label: 'Борд $number',
      excludeSemantics: true,
      onTap: () => onSelected(number),
      child: Material(
        key: ValueKey('board_$number'),
        color: isSelected ? colors.primary : colors.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: isSelected ? colors.primary : colors.outlineVariant,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => onSelected(number),
          child: SizedBox(
            width: width,
            height: 40,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$number',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: isSelected ? colors.onPrimary : colors.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
