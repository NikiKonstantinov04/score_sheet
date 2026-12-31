import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/double_dummy.dart';
import 'game_colors.dart';

/// Картите от записано разиграване, които подаряват взятки. Друго разиграване
/// иска нов ключ.
class PlayMistakes extends StatefulWidget {
  final String title;
  final Play play;

  /// Получава мястото на грешната карта в разиграването.
  final ValueChanged<int>? onSelected;

  const PlayMistakes({
    super.key,
    required this.title,
    required this.play,
    this.onSelected,
  });

  @override
  State<PlayMistakes> createState() => _PlayMistakesState();
}

class _PlayMistakesState extends State<PlayMistakes> {
  final _mistakes = <PlayMistake>[];
  int _checked = 0;
  bool _failed = false;

  int get _count => widget.play.cards.length;

  @override
  void initState() {
    super.initState();
    _check();
  }

  /// Карта по карта, за да се появяват грешките постепенно.
  Future<void> _check() async {
    for (var index = 0; index < _count; index++) {
      PlayMistake? mistake;
      try {
        mistake = await mistakeAt(widget.play, index);
      } catch (_) {
        if (mounted) setState(() => _failed = true);
        return;
      }
      if (!mounted) return;
      setState(() {
        if (mistake != null) _mistakes.add(mistake);
        _checked = index + 1;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            widget.title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        for (final mistake in _mistakes) _buildMistake(mistake),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: _failed
              ? Text(
                  'Анализът не успя след карта $_checked',
                  style: muted?.copyWith(color: theme.colorScheme.error),
                )
              : _checked < _count
              ? Text('Проверени $_checked от $_count карти…', style: muted)
              : _mistakes.isEmpty
              ? Text('Няма подарени взятки', style: muted)
              : null,
        ),
      ],
    );
  }

  Widget _buildMistake(PlayMistake mistake) {
    final onSelected = widget.onSelected;
    final given = mistake.given;
    return InkWell(
      key: ValueKey('mistake_${mistake.index}'),
      borderRadius: BorderRadius.circular(8),
      onTap: onSelected == null ? null : () => onSelected(mistake.index),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: 'Взятка ${mistake.trick}: ${mistake.hand.bgName}, ',
                    children: [
                      TextSpan(
                        text: Deal.cardText(mistake.card),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: suitColor(
                            context,
                            Suit.values[mistake.card ~/ 13],
                          ),
                        ),
                      ),
                      TextSpan(
                        text:
                            ' подарява $given '
                            '${given == 1 ? 'взятка' : 'взятки'}',
                      ),
                    ],
                  ),
                ),
              ),
              if (onSelected != null) const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
