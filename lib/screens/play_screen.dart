import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/double_dummy.dart';
import '../widgets/contract_text.dart';
import '../widgets/diagram_parts.dart';
import '../widgets/discard_guard.dart';
import '../widgets/game_colors.dart';

/// Разиграване карта по карта; double dummy анализът оценява всяка карта на
/// играча на ход.
class PlayScreen extends StatefulWidget {
  final Deal deal;
  final Contract contract;
  final Direction declarer;

  /// Записаната атака: разиграването започва с нея, ако е възможна.
  final int? lead;

  /// Записаното към борда разиграване, което се разглежда или продължава.
  final List<int> saved;

  /// Записва картите към борда (празен списък изтрива записаното) и връща
  /// дали е успяло. Без него, напр. от началния екран, няма запис.
  final Future<bool> Function(List<int> cards)? onSave;

  const PlayScreen({
    super.key,
    required this.deal,
    required this.contract,
    required this.declarer,
    this.lead,
    this.saved = const [],
    this.onSave,
  });

  @override
  State<PlayScreen> createState() => _PlayScreenState();
}

class _PlayScreenState extends State<PlayScreen> {
  static const _letters = ['N', 'E', 'S', 'W'];

  /// Цялата линия; след „Назад“ [_position] е преди края ѝ.
  late List<int> _line = _startLine();

  /// Завършеното се разглежда от атаката, а незавършеното се продължава.
  late int _position = _line.length == 52 ? 1 : _line.length;

  late Play _play = _playAt(_position);

  late List<int> _saved = widget.saved;

  /// При излизане се пита само ако линията е различна от тази.
  late List<int> _settled = _line;

  /// Взятките на декларанта след всяка карта, по изиграните дотогава карти;
  /// null = анализът не е успял.
  final _results = <String, List<int?>?>{};

  Play _playAt(int position) => Play(
    deal: widget.deal,
    contract: widget.contract,
    declarer: widget.declarer,
    cards: _line.sublist(0, position),
  );

  List<int> _startLine() {
    if (widget.saved.isNotEmpty) return widget.saved;
    final lead = widget.lead;
    final start = Play(
      deal: widget.deal,
      contract: widget.contract,
      declarer: widget.declarer,
    );
    return lead != null && start.isLegal(lead) ? [lead] : const [];
  }

  static String _key(List<int> cards) => cards.join(',');

  @override
  void initState() {
    super.initState();
    _analyse();
  }

  bool _fillingPast = false;

  /// Оценява текущия ход, а после и предишните, ако екранът не е започнал от
  /// атаката.
  Future<void> _analyse() async {
    await _evaluate(_play);
    if (_fillingPast) return;
    _fillingPast = true;
    while (mounted) {
      final missing = Iterable<int>.generate(_position)
          .where((i) => !_results.containsKey(_key(_line.sublist(0, i))))
          .lastOrNull;
      if (missing == null) break;
      await _evaluate(_playAt(missing));
    }
    _fillingPast = false;
  }

  Future<void> _evaluate(Play play) async {
    final key = _key(play.cards);
    if (play.isFinished || _results[key] != null) return;
    List<int?>? result;
    try {
      result = await analysePlay(play);
    } catch (_) {
      // Картите остават без оценка, но играта продължава.
    }
    if (mounted) setState(() => _results[key] = result);
  }

  void _goTo(int position) {
    setState(() {
      _position = position;
      _play = _playAt(position);
    });
    _analyse();
  }

  void _playCard(int card) {
    // Същата карта след „Назад“ пази останалата линия.
    if (_position == _line.length || _line[_position] != card) {
      _line = [..._line.sublist(0, _position), card];
    }
    _goTo(_position + 1);
  }

  /// Дали има какво да се запише; само атаката вече е в борда.
  bool get _canSave =>
      _line.isNotEmpty &&
      !listEquals(_line, _saved) &&
      !listEquals(_line, [widget.lead]);

  Future<bool> _save() async {
    final line = _line;
    final continues =
        line.length > _saved.length &&
        listEquals(line.sublist(0, _saved.length), _saved);
    if (!continues &&
        !await _confirm(
          'Замяна на разиграването',
          'Към борда вече е записано друго разиграване. Да се замени ли?',
          'Замени',
        )) {
      return false;
    }
    return _store(line);
  }

  Future<void> _deleteSaved() async {
    if (await _confirm(
      'Изтриване на разиграването',
      'Записаното към борда разиграване ще се изтрие. '
          'Резултатът не се променя.',
      'Изтрий',
    )) {
      await _store(const []);
    }
  }

  Future<bool> _store(List<int> cards) async {
    final stored = await widget.onSave!(cards);
    if (stored && mounted) {
      setState(() {
        _saved = cards;
        _settled = cards.isEmpty ? _line : cards;
      });
    }
    return stored;
  }

  Future<bool> _confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отказ'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  /// Колко взятки губи с [card] страната, която е на ход; null без анализ.
  int? _given(Play play, int card) {
    final result = _results[_key(play.cards)];
    final value = result?[card];
    if (value == null) return null;
    final values = result!.nonNulls;
    return play.declarerSideToPlay
        ? values.reduce(max) - value
        : value - values.reduce(min);
  }

  static String _givenText(int? given) => switch (given) {
    null => 'без оценка',
    0 => 'без загуба',
    1 => 'подарява 1 взятка',
    _ => 'подарява $given взятки',
  };

  /// Резултатът спрямо договора: „=“, „+1“, „-2“.
  String _overText(int declarerTricks) {
    final over = _play.overContract(declarerTricks);
    return over == 0
        ? '='
        : over > 0
        ? '+$over'
        : '$over';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Разиграване'),
        centerTitle: true,
        actions: [
          if (widget.onSave != null) ...[
            if (_saved.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Изтрий записаното разиграване',
                onPressed: _deleteSaved,
              ),
            IconButton(
              icon: const Icon(Icons.save_outlined),
              tooltip: 'Запази разиграването',
              onPressed: _canSave ? _save : null,
            ),
          ],
        ],
      ),
      body: DiscardGuard(
        dirty: widget.onSave != null && !listEquals(_line, _settled),
        onSave: _save,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => constraints.maxWidth >= 700
                // Масата остава на екрана и при хоризонтален телефон.
                ? Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: FittedBox(
                            child: SizedBox(width: 420, child: _buildTable()),
                          ),
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.all(16),
                          children: _buildMoves(),
                        ),
                      ),
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _buildTable(),
                      const SizedBox(height: 8),
                      ..._buildMoves(),
                    ],
                  ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            spacing: 8,
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _position > 0 ? () => _goTo(_position - 1) : null,
                  child: const Icon(
                    Icons.chevron_left,
                    semanticLabel: 'Карта назад',
                  ),
                ),
              ),
              Expanded(
                child: OutlinedButton(
                  // maybePop, за да се попита за незаписаното.
                  onPressed: () => Navigator.maybePop(context),
                  child: const Text('Стоп'),
                ),
              ),
              Expanded(
                child: OutlinedButton(
                  onPressed: _position < _line.length
                      ? () => _goTo(_position + 1)
                      : null,
                  child: const Icon(
                    Icons.chevron_right,
                    semanticLabel: 'Карта напред',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildMoves() => [
    _buildLastCard(),
    const SizedBox(height: 8),
    _play.isFinished ? _buildEnd() : _buildCards(),
    if (_position > 0) ...[const SizedBox(height: 16), _buildHistory()],
  ];

  Widget _buildTable() {
    const bold = TextStyle(fontWeight: FontWeight.bold);

    Widget hand(Direction direction) {
      final onTurn = !_play.isFinished && _play.turn == direction;
      final colors = Theme.of(context).colorScheme;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: onTurn
            ? BoxDecoration(
                color: colors.primaryContainer.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
              )
            : null,
        child: HandView(owners: _play.remaining, hand: direction),
      );
    }

    Widget box(String label, Widget child) => DiagramBox(
      child: Column(
        spacing: 4,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          child,
        ],
      ),
    );

    final values = _results[_key(_play.cards)]?.nonNulls;
    final expected = _play.isFinished
        ? _play.declarerTricks
        : values == null || values.isEmpty
        ? null
        : values.reduce(_play.declarerSideToPlay ? max : min);

    return DiagramGrid([
      box(
        'Договор',
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ContractText(widget.contract),
            Text(' ${_letters[widget.declarer.index]}', style: bold),
          ],
        ),
      ),
      hand(Direction.north),
      box(
        'Взятки',
        Text('NS ${_play.nsTricks}\nEW ${_play.ewTricks}', style: bold),
      ),
      hand(Direction.west),
      _buildTrick(),
      hand(Direction.east),
      box(
        _play.isFinished ? 'Резултат' : 'Прогноза',
        Text(
          expected == null ? '…' : '$expected (${_overText(expected)})',
          key: const ValueKey('expected'),
          style: bold,
        ),
      ),
      hand(Direction.south),
      box(
        'Взятка',
        Text('${min(14 - _play.tricksLeft, 13)} / 13', style: bold),
      ),
    ]);
  }

  /// Картите на масата; между взятките бледо се вижда последната.
  Widget _buildTrick() {
    final colors = Theme.of(context).colorScheme;
    final finished = _play.trick.isEmpty;
    final trick = finished ? _play.lastTrick : _play.trick;
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.primary, width: 2),
      ),
      child: Opacity(
        opacity: finished ? 0.45 : 1,
        child: Stack(
          children: [
            for (final (hand, card) in trick)
              Align(
                alignment: const [
                  Alignment.topCenter,
                  Alignment.centerRight,
                  Alignment.bottomCenter,
                  Alignment.centerLeft,
                ][hand.index],
                child: Text(
                  Deal.cardText(card),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: suitColor(context, Suit.values[card ~/ 13]),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Оценката на току-що изиграната карта.
  Widget _buildLastCard() {
    if (_position == 0) {
      return const Text(
        'Числото е резултатът спрямо договора след тази карта.\n'
        'Зелено – без загуба, червено – подарява взятка.',
        textAlign: TextAlign.center,
      );
    }
    final before = _playAt(_position - 1);
    final card = _line[_position - 1];
    final given = _given(before, card);
    return Text(
      '${before.turn.bgName} ${Deal.cardText(card)}: ${_givenText(given)}',
      key: const ValueKey('last_card'),
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.bold,
        color: given == null
            ? null
            : given == 0
            ? positiveColor(context)
            : negativeColor(context),
      ),
    );
  }

  Widget _buildEnd() {
    final over = _play.overContract(_play.declarerTricks);
    return Text(
      over >= 0
          ? 'Край: договорът е изпълнен (${_overText(_play.declarerTricks)})'
          : 'Край: договорът е паднал (${_overText(_play.declarerTricks)})',
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.bold,
        color: over >= 0 ? positiveColor(context) : negativeColor(context),
      ),
    );
  }

  /// Позволените карти на играча на ход с оценка на всяка; цялата ръка е в
  /// диаграмата.
  Widget _buildCards() {
    final key = _key(_play.cards);
    final ready = _results.containsKey(key);
    final result = _results[key];

    Widget cardButton(int card) {
      final value = result?[card];
      final given = _given(_play, card);
      final color = given == null
          ? Theme.of(context).colorScheme.onSurface
          : given == 0
          ? positiveColor(context)
          : negativeColor(context);
      return Semantics(
        button: true,
        enabled: ready,
        label: '${Deal.cardText(card)}, ${_givenText(given)}',
        excludeSemantics: true,
        onTap: ready ? () => _playCard(card) : null,
        child: Material(
          key: ValueKey('play_$card'),
          color: given == null ? null : color.withValues(alpha: 0.15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(
              color: given == null
                  ? Theme.of(context).colorScheme.outlineVariant
                  : color,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: ready ? () => _playCard(card) : null,
            child: SizedBox(
              width: 44,
              height: 48,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  children: [
                    Text(
                      Deal.cardText(card).substring(1),
                      style: const TextStyle(
                        fontSize: 18,
                        height: 1.2,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      value == null ? '' : _overText(value),
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.2,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'На ход: ${_play.turn.bgName}',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            if (!ready)
              const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else if (result == null)
              Text(
                'Анализът не успя',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
        for (final suit in const [
          Suit.spade,
          Suit.heart,
          Suit.diamond,
          Suit.club,
        ])
          if ([
                for (var rank = 12; rank >= 0; rank--)
                  if (_play.isLegal(Deal.cardIndex(suit, rank)))
                    Deal.cardIndex(suit, rank),
              ]
              case final cards when cards.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: Text(
                      suit.symbol,
                      style: TextStyle(
                        fontSize: 22,
                        color: suitColor(context, suit),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: cards.map(cardButton).toList(),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  /// Изиграните взятки, последната отгоре; в скоби е подареното.
  Widget _buildHistory() {
    final tricks = <Widget>[];
    var play = _playAt(0);
    var spans = <InlineSpan>[];

    void close([Direction? winner]) {
      tricks.add(
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '${tricks.length + 1}. '),
                ...spans,
                if (winner != null)
                  TextSpan(text: '→ ${_letters[winner.index]}'),
              ],
            ),
          ),
        ),
      );
      spans = [];
    }

    for (final card in _play.cards) {
      final given = _given(play, card);
      spans.addAll([
        TextSpan(text: '${_letters[play.turn.index]} '),
        TextSpan(
          text: Deal.cardText(card),
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: suitColor(context, Suit.values[card ~/ 13]),
          ),
        ),
        if (given != null && given > 0)
          TextSpan(
            text: ' (-$given)',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: negativeColor(context),
            ),
          ),
        const TextSpan(text: '   '),
      ]);
      play = play.play(card);
      if (play.trick.isEmpty) close(play.leader);
    }
    if (spans.isNotEmpty) close();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Изиграни взятки',
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        ...tricks.reversed,
      ],
    );
  }
}
