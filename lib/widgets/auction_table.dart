import 'package:flutter/material.dart';

import '../models/models.dart';
import 'game_colors.dart';

/// Анонсите в четири колони W, N, E, S, както обичайно се пишат; започва
/// дилърът.
class AuctionTable extends StatelessWidget {
  final Direction dealer;
  final List<Bid> bidding;

  const AuctionTable({super.key, required this.dealer, required this.bidding});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final cells = [
      for (var i = 0; i < (dealer.index + 1) % 4; i++) null,
      ...bidding,
    ];
    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(6),
          ),
          children: [
            for (final letter in const ['W', 'N', 'E', 'S'])
              Padding(
                padding: const EdgeInsets.all(4),
                child: Text(
                  letter,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
        for (var row = 0; row < cells.length; row += 4)
          TableRow(
            children: [
              for (var i = row; i < row + 4; i++)
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: Text(
                    i < cells.length ? cells[i]?.display ?? '' : '',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: i < cells.length && cells[i]?.suit != null
                          ? suitColor(context, cells[i]!.suit!)
                          : colors.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
