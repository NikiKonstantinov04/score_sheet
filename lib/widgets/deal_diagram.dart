import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/double_dummy.dart';
import 'contract_text.dart';
import 'game_colors.dart';

/// Класическата диаграма на борд: ръцете около масата, а в ъглите дилър и
/// зона, par, HCP и double dummy таблицата.
class DealDiagram extends StatelessWidget {
  final Deal deal;
  final Board board;

  /// null, докато се изчислява или ако анализът не е успял ([failed]).
  final DoubleDummy? result;
  final bool failed;

  /// Изиграните договори се отбелязват в таблицата (при отборно са до два).
  final List<Game> games;

  const DealDiagram({
    super.key,
    required this.deal,
    required this.board,
    this.result,
    this.failed = false,
    this.games = const [],
  });

  // Размерите са за телефон с ширина 360; иначе цялата диаграма се мащабира.
  static const _cell = 96.0;
  static const _gap = 8.0;
  static const _maxWidth = 420.0;

  static const _bold = TextStyle(fontWeight: FontWeight.bold);

  @override
  Widget build(BuildContext context) {
    Widget row(Widget left, Widget middle, Widget right) => Row(
      spacing: _gap,
      children: [
        for (final child in [left, middle, right])
          SizedBox.square(dimension: _cell, child: child),
      ],
    );

    return Center(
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
                    row(
                      _buildInfo(context),
                      _buildHand(context, Direction.north),
                      _buildPar(context),
                    ),
                    row(
                      _buildHand(context, Direction.west),
                      _buildTable(context),
                      _buildHand(context, Direction.east),
                    ),
                    row(
                      _buildHcp(context),
                      _buildHand(context, Direction.south),
                      _buildTricks(context),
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
  Widget _box(BuildContext context, Widget child) {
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

  Widget _label(BuildContext context, String text) => Text(
    text,
    style: TextStyle(
      fontSize: 12,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );

  Widget _buildInfo(BuildContext context) => _box(
    context,
    Column(
      children: [
        _label(context, 'Дилър'),
        Text(board.dealer.bgName, style: _bold),
        const SizedBox(height: 4),
        _label(context, 'Зона'),
        Text(board.zone.bgName, style: _bold),
      ],
    ),
  );

  Widget _buildPar(BuildContext context) {
    final result = this.result;
    final List<Widget> lines;
    if (failed) {
      lines = [
        Text(
          'Анализът\nне успя',
          textAlign: TextAlign.center,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ];
    } else if (result == null) {
      lines = const [
        SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        SizedBox(height: 6),
        Text('Изчислява се…'),
      ];
    } else {
      final score = result.parScore;
      lines = [
        if (score == 0) const Text('Всички пас', style: _bold),
        for (final par in result.parContracts)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ContractText(par.contract),
              Text(
                ' ${par.side}${switch (par.difference) {
                  0 => '',
                  > 0 => ' +${par.difference}',
                  _ => ' ${par.difference}',
                }}',
                style: _bold,
              ),
            ],
          ),
        Text(score == 0 ? '0' : 'NS ${score > 0 ? '+' : ''}$score'),
      ];
    }
    return _box(context, Column(children: [_label(context, 'Par'), ...lines]));
  }

  Widget _buildHand(BuildContext context, Direction hand) => Column(
    key: ValueKey('hand_${hand.name}'),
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
                  child: Text(_cards(deal.holding(hand, suit)), style: _bold),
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

  /// Масата с номера на борда; цветовете са като в заглавието на борда.
  Widget _buildTable(BuildContext context) {
    final theme = Theme.of(context);

    Widget side(Direction direction) {
      final isNS = direction == Direction.north || direction == Direction.south;
      final vulnerable =
          board.zone == Zones.all || board.zone == (isNS ? Zones.ns : Zones.ew);
      final color = vulnerable ? Colors.red : Colors.green;
      final dealer = board.dealer == direction;
      return Container(
        width: isNS ? 50 : 20,
        height: isNS ? 20 : 50,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: dealer ? Colors.white : color.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: dealer ? color : theme.dividerColor,
            width: dealer ? 2 : 1,
          ),
        ),
        child: RotatedBox(
          quarterTurns: isNS ? 0 : 1,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              direction.name.toUpperCase(),
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.5,
                color: dealer ? Colors.black : theme.colorScheme.onSurface,
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        side(Direction.north),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            side(Direction.west),
            SizedBox(
              width: 50,
              height: 52,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${board.number}',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ),
            side(Direction.east),
          ],
        ),
        side(Direction.south),
      ],
    );
  }

  Widget _buildHcp(BuildContext context) {
    Widget points(Direction hand) => SizedBox(
      width: 26,
      child: Text(
        '${deal.hcp(hand)}',
        key: ValueKey('hcp_${hand.name}'),
        textAlign: TextAlign.center,
        style: _bold,
      ),
    );
    return _box(
      context,
      Column(
        spacing: 6,
        children: [
          points(Direction.north),
          Row(
            children: [
              points(Direction.west),
              _label(context, 'HCP'),
              points(Direction.east),
            ],
          ),
          points(Direction.south),
        ],
      ),
    );
  }

  /// Нивото, което всяка ръка изпълнява (взятките минус 6).
  Widget _buildTricks(BuildContext context) {
    const hands = [
      (Direction.north, 'N'),
      (Direction.south, 'S'),
      (Direction.east, 'E'),
      (Direction.west, 'W'),
    ];

    Widget cell(String text, {Key? key, Color? color, bool marked = false}) =>
        Container(
          height: 16.5,
          alignment: Alignment.center,
          decoration: marked
              ? BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(4),
                )
              : null,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              key: key,
              style: _bold.copyWith(fontSize: 13, color: color),
            ),
          ),
        );

    String level(Direction hand, Suit suit) {
      final result = this.result;
      if (result == null) return '';
      final tricks = result.tricks(hand, suit);
      return tricks > 6 ? '${tricks - 6}' : '–';
    }

    return _box(
      context,
      SizedBox(
        width: 84,
        child: Table(
          columnWidths: const {0: FixedColumnWidth(12)},
          children: [
            TableRow(
              children: [
                const SizedBox(),
                for (final suit in Suit.values)
                  cell(suit.symbol, color: suitColor(context, suit)),
              ],
            ),
            for (final (hand, letter) in hands)
              TableRow(
                children: [
                  cell(
                    letter,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  for (final suit in Suit.values)
                    cell(
                      level(hand, suit),
                      key: ValueKey('dd_${hand.name}_${suit.name}'),
                      marked: games.any(
                        (g) => g.declarer == hand && g.contract?.suit == suit,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
