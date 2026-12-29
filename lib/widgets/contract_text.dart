import 'package:flutter/material.dart';

import '../models/models.dart';
import 'game_colors.dart';

/// Договорът с цветна боя: 4♠ X, или „Пас“ при четири паса.
class ContractText extends StatelessWidget {
  final Contract? contract;

  final double fontSize;

  const ContractText(this.contract, {super.key, this.fontSize = 15});

  @override
  Widget build(BuildContext context) {
    final contract = this.contract;
    if (contract == null) {
      return Text(
        'Пас',
        style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.bold),
      );
    }

    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: fontSize,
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
              fontSize: fontSize + 1,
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

/// Изиграното накратко: договор, декларант и резултат – `3NT W -1`.
class GameText extends StatelessWidget {
  final Game game;

  /// Надписът при четири паса.
  final String passText;

  const GameText(this.game, {super.key, this.passText = 'Пас'});

  static const _letters = {
    Direction.north: 'N',
    Direction.east: 'E',
    Direction.south: 'S',
    Direction.west: 'W',
  };

  @override
  Widget build(BuildContext context) {
    final contract = game.contract;
    if (contract == null) {
      return Text(
        passText,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
      );
    }
    final over = game.tricksWon - 6 - contract.level;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ContractText(contract, fontSize: 18),
        Text(
          ' ${_letters[game.declarer]} ',
          style: const TextStyle(fontSize: 17),
        ),
        Text(
          over == 0 ? '=' : signedText(over),
          style: TextStyle(
            fontSize: 17,
            color: over < 0
                ? negativeColor(context)
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
