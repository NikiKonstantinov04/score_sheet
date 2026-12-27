import 'package:flutter/material.dart';

import '../models/models.dart';
import 'game_colors.dart';

/// Девет карета 3 × 3: ръцете са около масата, а сведенията – в ъглите.
class DiagramGrid extends StatelessWidget {
  final List<Widget> children;

  const DiagramGrid(this.children, {super.key});

  // Размерите са за телефон с ширина 360; иначе цялата диаграма се мащабира.
  static const _cell = 96.0;
  static const _gap = 8.0;
  static const _maxWidth = 420.0;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _maxWidth),
      child: SizedBox(
        width: double.infinity,
        child: FittedBox(
          child: SizedBox(
            width: 3 * _cell + 2 * _gap,
            child: DefaultTextStyle.merge(
              style: const TextStyle(fontSize: 14, height: 1.2),
              child: Column(
                spacing: _gap,
                children: [
                  for (var i = 0; i < 9; i += 3)
                    Row(
                      spacing: _gap,
                      children: [
                        for (final child in children.sublist(i, i + 3))
                          SizedBox.square(dimension: _cell, child: child),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Каре в ъгъла; съдържанието се смалява, ако не се побира.
class DiagramBox extends StatelessWidget {
  final Widget child;

  const DiagramBox({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: FittedBox(fit: BoxFit.scaleDown, child: child),
    );
  }
}

/// Картите на една ръка по боя; [owners] са по [Deal.cardIndex].
class HandView extends StatelessWidget {
  final List<Direction?> owners;
  final Direction hand;

  HandView({required this.owners, required this.hand})
    : super(key: ValueKey('hand_${hand.name}'));

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (final suit in const [
        Suit.spade,
        Suit.heart,
        Suit.diamond,
        Suit.club,
      ])
        SizedBox(
          height: 21,
          child: Row(
            children: [
              SizedBox(
                width: 15,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    suit.symbol,
                    style: TextStyle(
                      fontSize: 16,
                      color: suitColor(context, suit),
                    ),
                  ),
                ),
              ),
              // Само по-дългите цветове (над около 6 карти) се смаляват.
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _cards(Deal.holdingOf(owners, hand, suit)),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );

  static String _cards(String holding) => holding.isEmpty
      ? '–'
      : holding.split('').map((c) => c == 'T' ? '10' : c).join(' ');
}
