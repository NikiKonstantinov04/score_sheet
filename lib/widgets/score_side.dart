import 'package:flutter/material.dart';

import 'game_colors.dart';

/// Едната страна на общия резултат: надпис и голямо число със знак.
class ScoreSide extends StatelessWidget {
  final String label;
  final int value;
  final double? victoryPoints; // само в отборно

  const ScoreSide({
    super.key,
    required this.label,
    required this.value,
    this.victoryPoints,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            // Печелившата страна е удебелена.
            fontWeight: value > 0 ? FontWeight.bold : FontWeight.normal,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value > 0 ? '+$value' : '$value',
            style: theme.textTheme.headlineLarge?.copyWith(
              fontWeight: FontWeight.w900,
              color: signColor(context, value) ?? theme.colorScheme.onSurface,
            ),
          ),
        ),
        if (victoryPoints != null)
          Text(
            '${victoryPoints!.toStringAsFixed(2)} VP',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
      ],
    );
  }
}
