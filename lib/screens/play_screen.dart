import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/double_dummy.dart';
import '../widgets/auction_table.dart';
import '../widgets/contract_text.dart';
import '../widgets/discard_guard.dart';
import '../widgets/game_colors.dart';
import '../widgets/play_table.dart';
import '../widgets/table_layout.dart';

/// Разиграване карта по карта; double dummy анализът оценява всяка карта на
/// играча на ход.
class PlayScreen extends StatefulWidget {
  final Deal deal;
  final Contract contract;
  final Direction declarer;

  /// За номера, дилъра и зоната; не влияе на разиграването.
  final Board? board;

  /// Анонсите на борда, ако са въведени.
  final List<Bid> bidding;

  /// Записаната атака: разиграването започва с нея, ако е възможна.
  final int? lead;

  /// Записаното към борда разиграване, което се разглежда или продължава.
  final List<int> saved;

  /// Записва картите към борда (празен списък изтрива записаното) и връща
  /// дали е успяло. Без него, напр. от началния екран, няма запис.
  final Future<bool> Function(List<int> cards)? onSave;

  /// Колко карти от [saved] са изиграни при отваряне; null = от атаката или от
  /// края, ако разиграването не е завършено.
  final int? position;

  const PlayScreen({
    super.key,
    required this.deal,
    required this.contract,
    required this.declarer,
    this.board,
    this.bidding = const [],
    this.lead,
    this.saved = const [],
    this.onSave,
    this.position,
  });

  @override
  State<PlayScreen> createState() => _PlayScreenState();
}

class _PlayScreenState extends State<PlayScreen> {
  static const _letters = ['N', 'E', 'S', 'W'];

  /// Цялата линия; след „Назад“ [_position] е преди края ѝ.
  late List<int> _line = _startLine();

  /// Завършеното се разглежда от атаката, а незавършеното се продължава.
  late int _position = switch (widget.position) {
    final position? when position <= _line.length => position,
    _ => _line.length == 52 ? 1 : _line.length,
  };

  late Play _play = _playAt(_position);

  late List<int> _saved = widget.saved;

  /// При излизане се пита само ако линията е различна от тази.
  late List<int> _settled = _line;

  /// Взятките на декларанта след всяка карта, по изиграните дотогава карти;
  /// null = анализът не е успял.
  final _results = <String, List<int?>?>{};

  /// Дали последната карта е изиграна току-що и трябва да долети.
  bool _forward = false;

  /// Дали се виждат double dummy оценките.
  bool _showDd = true;

  /// Автоматичното пускане на линията.
  Timer? _auto;

  /// Без оценката на текущия ход картите още не се играят.
  bool get _ready =>
      _play.isFinished || _results.containsKey(_key(_play.cards));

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
      _forward = position == _position + 1;
      _position = position;
      _play = _playAt(position);
    });
    _analyse();
  }

  /// Като [_goTo], но от потребителя: спира автоматичното пускане.
  void _move(int position) {
    _stopAuto();
    _goTo(position);
  }

  void _back() {
    if (_position > 0) _move(_position - 1);
  }

  void _next() {
    if (_position < _line.length) _move(_position + 1);
  }

  void _toggleDd() => setState(() => _showDd = !_showDd);

  void _stopAuto() {
    if (_auto == null) return;
    _auto!.cancel();
    setState(() => _auto = null);
  }

  void _toggleAuto() {
    if (_auto != null) return _stopAuto();
    // Малко повече от анимацията на прибраната взятка.
    _auto = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      _goTo(_position + 1);
      if (_position == _line.length) _stopAuto();
    });
    _goTo(_position + 1);
    if (_position == _line.length) _stopAuto();
  }

  @override
  void dispose() {
    _auto?.cancel();
    super.dispose();
  }

  void _playCard(int card) {
    _stopAuto();
    if (!_play.isLegal(card)) return;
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
    _stopAuto();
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
    _stopAuto();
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
    return result == null ? null : givenTricks(play, result, card);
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
        title: _buildTitle(),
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
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowLeft): _back,
            const SingleActivator(LogicalKeyboardKey.arrowRight): _next,
          },
          // Хваща стрелките и след клик извън бутоните.
          child: FocusScope(
            autofocus: true,
            child: Focus(
              autofocus: true,
              child: SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) =>
                      TableLayout.fits(constraints)
                      ? _buildColumns()
                      : constraints.maxWidth >= 700
                      ? _buildWide(constraints)
                      : _buildNarrow(constraints),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTitle() {
    final colors = Theme.of(context).colorScheme;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          if (widget.board case final board?)
            Container(
              constraints: const BoxConstraints(minWidth: 34),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '${board.number}',
                semanticsLabel: 'Борд ${board.number}',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: colors.onPrimary,
                ),
              ),
            ),
          ContractText(widget.contract, fontSize: 20),
          Text(
            _letters[widget.declarer.index],
            semanticsLabel: 'от ${widget.declarer.bgName}',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  static const _narrowTablePadding = 6.0;

  /// Височината на редовете в ръката на телефон. Масата е с предимство: тя
  /// заема цялата ширина, а редовете растат само ако остане място. На нисък
  /// телефон се смалява масата.
  static double _narrowRow(BoxConstraints constraints) {
    const others = 2 * 8 + 40 + 24 + 48 + 4 * 8 + 3 * 4;
    final height = constraints.maxHeight;
    final table =
        (constraints.maxWidth - 2 * _narrowTablePadding) /
        PlayTable.phoneSize.aspectRatio;
    final free = (height - others - table) / 4;
    return free.clamp(height >= 640 ? 42.0 : 38.0, 48.0).floorToDouble();
  }

  /// На телефон всичко е на един екран: масата заема останалото място и е
  /// почти до ръба, за да са буквите ѝ едри.
  Widget _buildNarrow(BoxConstraints constraints) {
    Widget inset(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: child,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        spacing: 8,
        children: [
          inset(_buildScore(showLogButton: true)),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _narrowTablePadding,
              ),
              // За разлика от Center така масата и расте.
              child: SizedBox.expand(
                child: FittedBox(child: _buildTable(phone: true)),
              ),
            ),
          ),
          inset(_buildStatus()),
          inset(_buildHand(rowHeight: _narrowRow(constraints))),
          inset(_buildTools()),
        ],
      ),
    );
  }

  /// Масата е в средата, отляво е изиграното, отдясно – ръката на ход.
  Widget _buildColumns() => Padding(
    padding: const EdgeInsets.all(12),
    child: TableLayout(
      aspectRatio: PlayTable.size.aspectRatio,
      left: Column(
        children: [
          _buildScore(showLogButton: false),
          Expanded(child: _buildLogList()),
        ],
      ),
      table: _buildTable(playable: true),
      right: Column(
        spacing: 8,
        children: [_buildStatus(), _buildHand(rowHeight: 72), _buildTools()],
      ),
    ),
  );

  Widget _buildWide(BoxConstraints constraints) {
    // При хоризонтален телефон няма място за изиграните взятки, а буквите в
    // диаграмата са малки за пръст.
    final showLog = constraints.maxHeight >= 480;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 16,
        children: [
          SizedBox(
            width: min(
              constraints.maxWidth * 0.55,
              (constraints.maxHeight - 24) * PlayTable.size.aspectRatio,
            ),
            child: FittedBox(child: _buildTable(playable: showLog)),
          ),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                spacing: 8,
                children: [
                  _buildScore(showLogButton: !showLog),
                  _buildStatus(),
                  _buildHand(
                    rowHeight: !showLog
                        ? null
                        : constraints.maxHeight >= 600
                        ? 64
                        : 50,
                  ),
                  if (!showLog) const Spacer(),
                  _buildTools(),
                  if (showLog) Expanded(child: _buildLogList()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLogList() =>
      ListView(padding: const EdgeInsets.only(top: 8), children: _buildLog());

  Widget _buildTable({bool playable = false, bool phone = false}) => PlayTable(
    phone: phone,
    play: _play,
    board: widget.board,
    forward: _forward,
    given: _showDd ? (card) => _given(_play, card) : null,
    onPlay: playable && _ready ? _playCard : null,
  );

  /// Взятките на двете страни, поредната взятка и прогнозата.
  Widget _buildScore({required bool showLogButton}) {
    final colors = Theme.of(context).colorScheme;
    const bold = TextStyle(fontSize: 20, fontWeight: FontWeight.bold);

    Widget side(String label, int tricks) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        Text(label, style: TextStyle(color: colors.onSurfaceVariant)),
        // Новият брой „изскача“, за да се види кой е взел.
        TweenAnimationBuilder<double>(
          key: ValueKey('$label$tricks'),
          tween: Tween(begin: tricks == 0 ? 1 : 1.6, end: 1),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
          builder: (context, scale, child) =>
              Transform.scale(scale: scale, child: child),
          child: Text(
            '$tricks',
            key: ValueKey('tricks_${label.toLowerCase()}'),
            style: bold,
          ),
        ),
      ],
    );

    final values = _results[_key(_play.cards)]?.nonNulls;
    final expected = _play.isFinished
        ? _play.declarerTricks
        : values == null || values.isEmpty
        ? null
        : values.reduce(_play.declarerSideToPlay ? max : min);
    final over = expected == null ? null : _play.overContract(expected);

    return SizedBox(
      height: 40,
      child: Row(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                spacing: 14,
                children: [
                  side('NS', _play.nsTricks),
                  side('EW', _play.ewTricks),
                  Text(
                    'Взятка ${min(14 - _play.tricksLeft, 13)} / 13',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          if (_showDd || _play.isFinished)
            Tooltip(
              message: _play.isFinished
                  ? 'Резултат: взятки на декларанта'
                  : 'Прогноза: взятки на декларанта при най-добра игра',
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: over == null
                      ? colors.surfaceContainerHighest
                      : (over >= 0
                                ? positiveColor(context)
                                : negativeColor(context))
                            .withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  expected == null ? '…' : '$expected (${_overText(expected)})',
                  key: const ValueKey('expected'),
                  style: bold,
                ),
              ),
            ),
          if (showLogButton)
            IconButton(
              icon: const Icon(Icons.format_list_numbered),
              tooltip: 'Анонси и изиграни взятки',
              onPressed: _showLog,
            ),
        ],
      ),
    );
  }

  /// Кой е на ход и оценката на току-що изиграната карта.
  Widget _buildStatus() {
    return SizedBox(
      height: 24,
      child: Row(
        spacing: 8,
        children: [
          Text(
            _play.isFinished ? 'Край' : 'На ход: ${_play.turn.bgName}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          if (!_ready)
            const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: _buildLastCard(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLastCard() {
    final muted = TextStyle(
      fontSize: 14,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    if (_ready && !_play.isFinished && _results[_key(_play.cards)] == null) {
      return Text(
        'Анализът не успя',
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      );
    }
    if (_position == 0) {
      return Text(
        _showDd ? 'Числото е спрямо договора' : 'Оценките са скрити',
        style: muted,
      );
    }
    final before = _playAt(_position - 1);
    final card = _line[_position - 1];
    final name = '${before.turn.bgName} ${Deal.cardText(card)}';
    if (!_showDd) return Text(name, style: muted);
    final given = _given(before, card);
    return Text(
      '$name: ${_givenText(given)}',
      key: const ValueKey('last_card'),
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.bold,
        color: given == null
            ? null
            : given == 0
            ? positiveColor(context)
            : negativeColor(context),
      ),
    );
  }

  static const _suits = [Suit.spade, Suit.heart, Suit.diamond, Suit.club];

  /// Картите на играча на ход в [suit], от най-високата.
  List<int> _cardsOnTurn(Suit suit) => [
    for (var rank = 12; rank >= 0; rank--)
      if (_play.remaining[Deal.cardIndex(suit, rank)] == _play.turn)
        Deal.cardIndex(suit, rank),
  ];

  /// Ръката на ход, всяка боя на свой ред с височина [rowHeight]. Без нея
  /// картите са една след друга в два реда – за хоризонтален телефон.
  Widget _buildHand({double? rowHeight}) {
    const gap = 4.0;
    // Мястото е постоянно, за да не подскача екранът към края.
    final height = rowHeight == null ? 2 * 54 + gap : 4 * rowHeight + 3 * gap;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: _play.isFinished
          ? Center(child: _buildEnd())
          : TweenAnimationBuilder<double>(
              // Всеки ход показва друга ръка.
              key: ValueKey('hand_at_$_position'),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              builder: (context, shown, child) => Opacity(
                opacity: shown,
                child: Transform.translate(
                  offset: Offset(0, 10 * (1 - shown)),
                  child: child,
                ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) => rowHeight == null
                    ? _buildCompactHand(constraints.maxWidth, gap)
                    : _buildSuitRows(constraints.maxWidth, gap, rowHeight),
              ),
            ),
    );
  }

  Widget _buildCompactHand(double maxWidth, double gap) => Wrap(
    spacing: gap,
    runSpacing: gap,
    children: [
      for (final suit in _suits)
        for (final card in _cardsOnTurn(suit))
          SizedBox(
            width: min(56, ((maxWidth - 6 * gap) / 7).floorToDouble()),
            height: 54,
            child: _buildCard(card, height: 54, showSuit: true),
          ),
    ],
  );

  Widget _buildSuitRows(double maxWidth, double gap, double rowHeight) {
    const symbolWidth = 26.0;
    final suits = {for (final suit in _suits) suit: _cardsOnTurn(suit)};
    // Картите са по-тесни само при цвят с повече от 7 карти.
    final longest = suits.values.fold(7, (n, cards) => max(n, cards.length));
    final width = min(
      56.0,
      ((maxWidth - symbolWidth) / longest - gap).floorToDouble(),
    );
    return Column(
      spacing: gap,
      children: [
        for (final MapEntry(key: suit, value: cards) in suits.entries)
          SizedBox(
            height: rowHeight,
            child: Row(
              spacing: gap,
              children: [
                SizedBox(
                  width: symbolWidth - gap,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      suit.symbol,
                      key: ValueKey('suit_${suit.name}'),
                      style: TextStyle(
                        fontSize: 22,
                        color: suitColor(context, suit),
                      ),
                    ),
                  ),
                ),
                if (cards.isEmpty)
                  Text(
                    '–',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                for (final card in cards)
                  SizedBox(
                    width: width,
                    height: rowHeight,
                    child: _buildCard(card, height: rowHeight, showSuit: false),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  /// Карта за игра с оценката ѝ; непозволените са бледи. Буквите растат с
  /// [height], а оценката заема почти половината карта. На ниските карти на
  /// телефон делът ѝ е малко по-голям, за да се чете.
  Widget _buildCard(
    int card, {
    required double height,
    required bool showSuit,
  }) {
    final strip = (height * (height < 50 ? 0.48 : 0.45)).roundToDouble();
    final colors = Theme.of(context).colorScheme;
    final legal = _play.isLegal(card);
    final result = _showDd ? _results[_key(_play.cards)] : null;
    final value = result?[card];
    final given = _showDd ? _given(_play, card) : null;
    final good = given == 0;
    final color = given == null
        ? colors.outlineVariant
        : good
        ? positiveColor(context)
        : negativeColor(context);
    final onTap = _ready && legal ? () => _playCard(card) : null;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: legal && _showDd
          ? '${Deal.cardText(card)}, ${_givenText(given)}'
          : Deal.cardText(card),
      excludeSemantics: true,
      onTap: onTap,
      child: Opacity(
        opacity: legal ? 1 : 0.4,
        child: Material(
          key: ValueKey('play_$card'),
          color: colors.surfaceContainerLowest,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: color, width: given == null ? 1 : 1.5),
          ),
          child: InkWell(
            onTap: onTap,
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        Deal.cardText(card).substring(showSuit ? 0 : 1),
                        style: TextStyle(
                          fontSize: height * 0.4,
                          height: 1.1,
                          fontWeight: FontWeight.bold,
                          color: suitColor(context, Suit.values[card ~/ 13]),
                        ),
                      ),
                    ),
                  ),
                ),
                if (value != null)
                  // Без загуба е плътно, а подаряващата е само с контур, за да
                  // не се разчита единствено на цвета.
                  Container(
                    height: strip,
                    alignment: Alignment.center,
                    color: good ? color : color.withValues(alpha: 0.15),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _overText(value),
                        style: TextStyle(
                          fontSize: strip * 0.8,
                          height: 1.1,
                          fontWeight: FontWeight.bold,
                          color: good ? colors.surfaceContainerLowest : color,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEnd() {
    final over = _play.overContract(_play.declarerTricks);
    return Text(
      over >= 0
          ? 'Договорът е изпълнен (${_overText(_play.declarerTricks)})'
          : 'Договорът е паднал (${_overText(_play.declarerTricks)})',
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.bold,
        color: over >= 0 ? positiveColor(context) : negativeColor(context),
      ),
    );
  }

  Widget _buildTools() {
    final canBack = _position > 0;
    final canNext = _position < _line.length;

    Widget tool(IconData icon, String label, VoidCallback? onPressed) =>
        Expanded(
          child: Tooltip(
            message: label,
            excludeFromSemantics: true,
            child: OutlinedButton(
              style: _toolStyle,
              onPressed: onPressed,
              child: Icon(icon, semanticLabel: label),
            ),
          ),
        );

    return Row(
      spacing: 6,
      children: [
        tool(
          Icons.skip_previous,
          'В началото',
          canBack ? () => _move(0) : null,
        ),
        tool(Icons.chevron_left, 'Карта назад', canBack ? _back : null),
        tool(Icons.chevron_right, 'Карта напред', canNext ? _next : null),
        Expanded(
          child: Semantics(
            toggled: _showDd,
            child: Tooltip(
              message: _showDd ? 'Скрий оценките' : 'Покажи оценките',
              child: _showDd
                  ? FilledButton(
                      style: _toolStyle,
                      onPressed: _toggleDd,
                      child: const Text('DD'),
                    )
                  : OutlinedButton(
                      style: _toolStyle,
                      onPressed: _toggleDd,
                      child: const Text('DD'),
                    ),
            ),
          ),
        ),
        tool(
          _auto == null ? Icons.play_arrow : Icons.pause,
          _auto == null ? 'Пусни сам' : 'Пауза',
          canNext || _auto != null ? _toggleAuto : null,
        ),
      ],
    );
  }

  static const _toolStyle = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, 48)),
    maximumSize: WidgetStatePropertyAll(Size(double.infinity, 48)),
    padding: WidgetStatePropertyAll(EdgeInsets.zero),
  );

  void _showLog() {
    _stopAuto();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: _buildLog(),
        ),
      ),
    );
  }

  List<Widget> _buildLog() => [
    if (_buildBidding() case final bidding?) ...[
      bidding,
      const SizedBox(height: 16),
    ],
    _buildHistory(),
  ];

  /// Анонсите в четири колони, започва дилърът.
  Widget? _buildBidding() {
    final board = widget.board;
    if (board == null || widget.bidding.isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        _heading('Анонси'),
        AuctionTable(dealer: board.dealer, bidding: widget.bidding),
      ],
    );
  }

  Widget _heading(String text) => Text(
    text,
    style: Theme.of(context).textTheme.titleSmall
        ?.copyWith(fontWeight: FontWeight.bold),
  );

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
        if (_showDd && given != null && given > 0)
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
        _heading('Изиграни взятки'),
        if (tricks.isEmpty) const Text('Още няма изиграни карти'),
        ...tricks.reversed,
      ],
    );
  }
}
