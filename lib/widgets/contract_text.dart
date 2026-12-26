import 'package:flutter/material.dart';

import '../models/models.dart';
import 'game_colors.dart';

/// Договорът с цветна боя: 4♠ X, или „Пас“ при четири паса.
class ContractText extends StatelessWidget {
  final Contract? contract;

  const ContractText(this.contract, {super.key});

  @override
  Widget build(BuildContext context) {
    final contract = this.contract;
    if (contract == null) {
      return const Text(
        'Пас',
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
      );
    }

    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: 15,
          color: Theme.of(context).colorScheme.onSurface,
        ),
        children: [
          TextSpan(
            text: '${contract.level}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          TextSpan(
            text: contract.suit.symbol,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: suitColor(context, contract.suit),
              fontSize: 16,
            ),
          ),
          if (contract.doubled)
            TextSpan(
              text: ' X',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: negativeColor(context),
              ),
            ),
          if (contract.redoubled)
            TextSpan(
              text: ' XX',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: redoubleColor(context),
              ),
            ),
        ],
      ),
    );
  }
}
