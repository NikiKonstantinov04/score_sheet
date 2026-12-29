import 'package:flutter/material.dart';

import '../models/models.dart';
import 'game_colors.dart';

/// Надпис, който изпълва бутона – така всички в реда са еднакво широки.
Widget chipLabel(Widget child) => SizedBox(
  width: double.infinity,
  height: 40,
  child: Center(
    child: FittedBox(fit: BoxFit.scaleDown, child: child),
  ),
);

/// Бутони на един ред с равна ширина.
class ChipRow extends StatelessWidget {
  final List<Widget> children;

  const ChipRow({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Row(
    spacing: 6,
    children: [for (final child in children) Expanded(child: child)],
  );
}

/// Бутоните 1–7 за нивото на договора.
class LevelChips extends StatelessWidget {
  final int? selected;
  final ValueChanged<int> onSelected;

  const LevelChips({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ChipRow(
      children: List.generate(7, (i) {
        final level = i + 1;
        final isSelected = selected == level;
        return ChoiceChip(
          label: chipLabel(
            Text(
              '$level',
              style: TextStyle(
                fontSize: 17,
                fontWeight: isSelected ? FontWeight.w900 : null,
                color: isSelected ? colors.onPrimary : null,
              ),
            ),
          ),
          labelPadding: EdgeInsets.zero,
          padding: const EdgeInsets.all(2),
          selected: isSelected,
          selectedColor: colors.primary,
          showCheckmark: false,
          onSelected: (_) => onSelected(level),
        );
      }),
    );
  }
}

/// Боите и без коз; повторно докосване връща null.
class SuitChips extends StatelessWidget {
  final Suit? selected;
  final ValueChanged<Suit?> onSelected;

  const SuitChips({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => ChipRow(
    children: Suit.values.map((suit) {
      final isSelected = selected == suit;
      final color = suitColor(context, suit);
      return ChoiceChip(
        label: chipLabel(
          Text(
            suit.symbol,
            style: TextStyle(
              color: color,
              fontSize: 22,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
        labelPadding: EdgeInsets.zero,
        padding: const EdgeInsets.all(2),
        selected: isSelected,
        showCheckmark: false,
        onSelected: (value) => onSelected(value ? suit : null),
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest
            .withValues(alpha: 0.5),
        selectedColor: color.withValues(alpha: 0.15),
        side: BorderSide(
          color: isSelected ? color : Colors.transparent,
          width: isSelected ? 2 : 1,
        ),
      );
    }).toList(),
  );
}

/// Избор на декларант; [selected] е null, докато не е избран, а [onSelected] –
/// когато няма такъв.
class DeclarerSelector extends StatelessWidget {
  final Direction? selected;
  final ValueChanged<Direction>? onSelected;

  const DeclarerSelector({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: SegmentedButton<Direction>(
      segments: const [
        ButtonSegment(value: Direction.north, label: Text('N')),
        ButtonSegment(value: Direction.east, label: Text('E')),
        ButtonSegment(value: Direction.south, label: Text('S')),
        ButtonSegment(value: Direction.west, label: Text('W')),
      ],
      showSelectedIcon: false,
      emptySelectionAllowed: selected == null,
      selected: {?selected},
      onSelectionChanged: onSelected == null
          ? null
          : (selection) => onSelected!(selection.first),
    ),
  );
}
