import 'package:flutter/material.dart';

import '../models/models.dart';
import 'game_colors.dart';

/// Всичките 52 карти, подредени по боя от асо до двойка.
class CardGrid extends StatelessWidget {
  final Widget Function(Suit suit, int rank) buildCard;

  const CardGrid({super.key, required this.buildCard});

  static const _suits = [Suit.spade, Suit.heart, Suit.diamond, Suit.club];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final suit in _suits)
          _buildSuit(context, suit, constraints.maxWidth),
      ],
    ),
  );

  Widget _buildSuit(BuildContext context, Suit suit, double width) {
    const symbolWidth = 28.0;
    // На телефон боята е на два реда, за да се уцелват картите с пръст.
    final perRow = width >= 600 ? 13 : 7;
    final cardWidth = ((width - symbolWidth) / perRow).floorToDouble();

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: symbolWidth,
            child: Text(
              suit.symbol,
              style: TextStyle(fontSize: 22, color: suitColor(context, suit)),
            ),
          ),
          Expanded(
            child: Wrap(
              children: [
                for (var rank = 12; rank >= 0; rank--)
                  SizedBox(
                    width: cardWidth,
                    height: 44,
                    child: buildCard(suit, rank),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
