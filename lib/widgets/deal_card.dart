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

  /// null – картите само се гледат, а без [deal] са скрити до края на играта.
  final VoidCallback? onEdit;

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
      margin: EdgeInsets.zero,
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
                    if (widget.onEdit != null)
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
                    widget.onEdit == null
                        ? 'Картите ще се покажат, след като запишете резултата'
                        : 'Натиснете, за да въведете картите за анализ',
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
                          if (game.lead != null)
                            _LeadComparison(
                              key: ValueKey((
                                widget.deal!.toPbn(),
                                game.declarer,
                                game.contract!.suit,
                              )),
                              deal: widget.deal!,
                              game: game,
                              possible: result.tricks(
                                game.declarer!,
                                game.contract!.suit,
                              ),
                            ),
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

/// Дали атаката е подарила взятки на декларанта.
/// Друго раздаване, декларант или коз искат нов ключ.
class _LeadComparison extends StatefulWidget {
  final Deal deal;
  final Game game;
  final int possible; // взятките на декларанта при най-добра атака

  const _LeadComparison({
    super.key,
    required this.deal,
    required this.game,
    required this.possible,
  });

  @override
  State<_LeadComparison> createState() => _LeadComparisonState();
}

class _LeadComparisonState extends State<_LeadComparison> {
  late final _leads = analysePlay(
    Play(
      deal: widget.deal,
      contract: widget.game.contract!,
      declarer: widget.game.declarer!,
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _leads,
    builder: (context, snapshot) {
      final lead = widget.game.lead!;
      final String text;
      Color? color;
      if (snapshot.hasError) {
        text = 'анализът не успя';
      } else if (!snapshot.hasData) {
        text = 'изчислява се…';
      } else if (snapshot.data![lead] case final tricks?) {
        final given = tricks - widget.possible;
        text = given == 0
            ? 'без загуба'
            : 'подарява $given ${given == 1 ? 'взятка' : 'взятки'}';
        color = given == 0 ? positiveColor(context) : negativeColor(context);
      } else {
        final leader = Game.leaderFor(widget.game.declarer!);
        text = 'не е в ръката на ${leader.bgName}';
        color = Theme.of(context).colorScheme.error;
      }
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text.rich(
          TextSpan(
            text: 'Атака ${Deal.cardText(lead)}: ',
            children: [
              TextSpan(
                text: text,
                style: TextStyle(color: color, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          textAlign: TextAlign.center,
        ),
      );
    },
  );
}
