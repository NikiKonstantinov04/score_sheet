import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/double_dummy.dart';
import 'deal_diagram.dart';
import 'game_colors.dart';

/// Карта „Разпределение“: диаграма с double dummy анализа и сравнение с играта.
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
          // Отстрани е по-малко, за да има място за диаграмата на телефон.
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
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
              ),
              const SizedBox(height: 8),
              if (_analysis == null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'Натиснете, за да въведете картите за анализ',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                FutureBuilder(
                  future: _analysis,
                  builder: (context, snapshot) {
                    final done =
                        snapshot.connectionState == ConnectionState.done;
                    // Докато се смята нов борд, старият анализ не важи.
                    final result = done ? snapshot.data : null;
                    final game = widget.game;
                    return Column(
                      children: [
                        DealDiagram(
                          deal: widget.deal!,
                          board: widget.board,
                          result: result,
                          failed: done && result == null,
                          games: [?game],
                        ),
                        if (result != null &&
                            game != null &&
                            !game.isPassedOut) ...[
                          const SizedBox(height: 12),
                          _buildComparison(result, game),
                        ],
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _signed(int value) => value > 0 ? '+$value' : '$value';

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
