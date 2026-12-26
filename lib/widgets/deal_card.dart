import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/double_dummy.dart';
import 'game_colors.dart';

/// Карта „Разпределение“: double dummy таблица, par и сравнение с играта.
class DealCard extends StatefulWidget {
  final Deal? deal;
  final Board board;

  /// Въведеният договор и взетите взятки; null, ако още няма договор.
  final Game? game;
  final VoidCallback onEdit;

  const DealCard({
    super.key,
    required this.deal,
    required this.board,
    required this.game,
    required this.onEdit,
  });

  @override
  State<DealCard> createState() => _DealCardState();
}

class _DealCardState extends State<DealCard>
    with AutomaticKeepAliveClientMixin {
  // При скролване анализът не се смята наново.
  @override
  bool get wantKeepAlive => true;

  Future<DoubleDummy>? _analysis;

  @override
  void initState() {
    super.initState();
    _analyse();
  }

  @override
  void didUpdateWidget(DealCard old) {
    super.didUpdateWidget(old);
    if (old.deal != widget.deal || old.board.number != widget.board.number) {
      _analyse();
    }
  }

  void _analyse() {
    final deal = widget.deal;
    _analysis = deal == null ? null : analyseDoubleDummy(deal, widget.board);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: InkWell(
        onTap: widget.onEdit,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Разпределение',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.edit_outlined,
                    size: 20,
                    color: theme.colorScheme.primary.withValues(alpha: 0.7),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_analysis == null)
                Text(
                  'Натиснете, за да въведете картите за анализ',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              else
                FutureBuilder(
                  future: _analysis,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Row(
                        children: [
                          SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 12),
                          Expanded(child: Text('Изчислява се…')),
                        ],
                      );
                    }
                    final result = snapshot.data;
                    if (result == null) {
                      return Text(
                        'Анализът не успя',
                        style: TextStyle(color: theme.colorScheme.error),
                      );
                    }
                    return _buildAnalysis(theme, result);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAnalysis(ThemeData theme, DoubleDummy result) {
    const bold = TextStyle(fontWeight: FontWeight.bold);
    const hands = [
      (Direction.north, 'N'),
      (Direction.south, 'S'),
      (Direction.east, 'E'),
      (Direction.west, 'W'),
    ];
    final game = widget.game;

    Widget cell(Widget child, {bool highlighted = false}) => Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: highlighted
          ? BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(6),
            )
          : null,
      child: child,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Table(
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              children: [
                const SizedBox(),
                for (final suit in Suit.values)
                  cell(
                    Text(
                      suit.symbol,
                      style: bold.copyWith(color: suitColor(context, suit)),
                    ),
                  ),
              ],
            ),
            for (final (hand, letter) in hands)
              TableRow(
                children: [
                  cell(Text(letter, style: bold)),
                  for (final suit in Suit.values)
                    cell(
                      Text('${result.tricks(hand, suit)}'),
                      highlighted:
                          game?.declarer == hand &&
                          game?.contract?.suit == suit,
                    ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(_parText(result), style: bold),
        if (game != null && !game.isPassedOut) ...[
          const SizedBox(height: 4),
          _buildComparison(result, game),
        ],
      ],
    );
  }

  static String _signed(int value) => value > 0 ? '+$value' : '$value';

  static String _parText(DoubleDummy result) {
    if (result.parScore == 0) return 'Par: всички пас, 0';
    final contracts = result.parContracts
        .map((p) {
          final c = p.contract;
          final difference = p.difference == 0 ? '=' : _signed(p.difference);
          return '${c.level}${c.suit.symbol}${c.doubled ? ' X' : ''} '
              '${p.side} $difference';
        })
        .join(', ');
    return 'Par: $contracts (NS ${_signed(result.parScore)})';
  }

  Widget _buildComparison(DoubleDummy result, Game game) {
    final possible = result.tricks(game.declarer!, game.contract!.suit);
    final difference = game.tricksWon - possible;
    return Text.rich(
      TextSpan(
        text: 'Взети ${game.tricksWon}, възможни $possible',
        children: [
          if (difference != 0)
            TextSpan(
              text: ' (${_signed(difference)})',
              style: TextStyle(
                color: signColor(context, difference),
                fontWeight: FontWeight.bold,
              ),
            ),
        ],
      ),
    );
  }
}
