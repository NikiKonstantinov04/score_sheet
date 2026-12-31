import 'package:flutter/material.dart';

import '../models/models.dart';
import 'game_colors.dart';

/// Масата при разиграване: четирите ръце върху зелено сукно и взятката в
/// средата. Изиграната карта долита от ръката, а пълната взятка отива при
/// този, който я е взел.
class PlayTable extends StatefulWidget {
  final Play play;

  /// За дилъра и зоната; без него те не се показват.
  final Board? board;

  /// Дали последната карта е изиграна току-що. След „Назад“ няма анимация.
  final bool forward;

  /// Колко взятки губи картата; null = без оценка.
  final int? Function(int card)? given;

  /// Картите на играча на ход се играят и направо от диаграмата; null на
  /// телефон, където буквите са твърде малки за пръст.
  final ValueChanged<int>? onPlay;

  /// Подредбата за вертикален телефон: [phoneSize] вместо [size].
  final bool phone;

  const PlayTable({
    super.key,
    required this.play,
    this.board,
    this.forward = false,
    this.given,
    this.onPlay,
    this.phone = false,
  });

  /// Масата се чертае в този размер и се мащабира цялата.
  static const size = Size(344, 324);

  /// На телефон ширината е границата, затова масата е по-висока, а буквите са
  /// по-едри спрямо нея.
  static const phoneSize = Size(392, 403);

  @override
  State<PlayTable> createState() => _PlayTableState();
}

/// Местата и размерите в двете подредби на масата.
class _Metrics {
  final Size size;

  /// Картата от взятката и буквите върху нея.
  final Size card;
  final double cardFont;

  /// Местата на ръцете, по [Direction].
  final List<Rect> hands;

  /// Центровете на картите от взятката, по [Direction].
  final List<Offset> slots;

  /// Дилърът и зоната, горе вляво.
  final Rect info;
  final double infoFont;

  /// Редът с името на ръката и редовете с боите.
  final double nameHeight;
  final double nameFont;
  final double suitHeight;
  final double suitFont;

  const _Metrics({
    required this.size,
    required this.card,
    required this.cardFont,
    required this.hands,
    required this.slots,
    required this.info,
    required this.infoFont,
    required this.nameHeight,
    required this.nameFont,
    required this.suitHeight,
    required this.suitFont,
  });

  static const wide = _Metrics(
    size: PlayTable.size,
    card: Size(38, 46),
    cardFont: 17,
    hands: [
      Rect.fromLTWH(112, 8, 120, 98),
      Rect.fromLTWH(232, 113, 104, 98),
      Rect.fromLTWH(112, 218, 120, 98),
      Rect.fromLTWH(8, 113, 104, 98),
    ],
    slots: [
      Offset(172, 133),
      Offset(211, 162),
      Offset(172, 191),
      Offset(133, 162),
    ],
    info: Rect.fromLTWH(12, 12, 92, 80),
    infoFont: 12,
    nameHeight: 15,
    nameFont: 11,
    suitHeight: 18,
    suitFont: 14,
  );

  static const phone = _Metrics(
    size: PlayTable.phoneSize,
    card: Size(40, 56),
    cardFont: 20,
    hands: [
      Rect.fromLTWH(116, 8, 160, 125),
      Rect.fromLTWH(258, 139, 126, 125),
      Rect.fromLTWH(116, 270, 160, 125),
      Rect.fromLTWH(8, 139, 126, 125),
    ],
    slots: [
      Offset(196, 172.5),
      Offset(237, 201.5),
      Offset(196, 230.5),
      Offset(155, 201.5),
    ],
    info: Rect.fromLTWH(12, 12, 98, 110),
    infoFont: 15,
    nameHeight: 18,
    nameFont: 13,
    suitHeight: 24,
    suitFont: 20,
  );
}

class _PlayTableState extends State<PlayTable>
    with SingleTickerProviderStateMixin {
  static const _winner = Color(0xFFF2C14E);

  _Metrics get _metrics => widget.phone ? _Metrics.phone : _Metrics.wide;

  /// Пълната взятка първо се вижда, а в края на анимацията се прибира.
  late final _collect = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );
  late final _collected = CurvedAnimation(
    parent: _collect,
    curve: const Interval(0.72, 1, curve: Curves.easeIn),
  );

  @override
  void didUpdateWidget(PlayTable old) {
    super.didUpdateWidget(old);
    if (identical(old.play, widget.play)) return;
    _collect.value = 0;
    // При изключени анимации взятката остава на масата до следващата карта.
    if (widget.forward &&
        widget.play.trick.isEmpty &&
        !MediaQuery.disableAnimationsOf(context)) {
      _collect.forward();
    }
  }

  @override
  void dispose() {
    _collected.dispose();
    _collect.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final play = widget.play;
    final complete = play.trick.isEmpty;
    final trick = complete ? play.lastTrick : play.trick;
    return SizedBox.fromSize(
      size: _metrics.size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF16402A) : const Color(0xFF1F5B3A),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Stack(
          children: [
            if (widget.board case final board?) _buildInfo(board),
            for (final hand in Direction.values)
              Positioned.fromRect(
                rect: _metrics.hands[hand.index],
                child: _buildHand(hand),
              ),
            for (final (i, (hand, card)) in trick.indexed)
              _buildTrickCard(
                hand,
                card,
                flies: widget.forward && i == trick.length - 1,
                wins: complete && hand == play.leader,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfo(Board board) => Positioned.fromRect(
    rect: _metrics.info,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.topLeft,
      child: DefaultTextStyle.merge(
        style: TextStyle(
          color: Colors.white,
          fontSize: _metrics.infoFont,
          height: 1.3,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Дилър'),
            Text(
              board.dealer.bgName,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const Text('Зона'),
            Text(
              board.zone.bgName,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildHand(Direction hand) {
    final colors = Theme.of(context).colorScheme;
    final play = widget.play;
    final onTurn = !play.isFinished && play.turn == hand;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: onTurn ? _winner : colors.surfaceContainerLowest,
          width: 2.5,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(height: _metrics.nameHeight, child: _buildName(hand)),
          for (final suit in const [
            Suit.spade,
            Suit.heart,
            Suit.diamond,
            Suit.club,
          ])
            SizedBox(
              height: _metrics.suitHeight,
              child: _buildSuit(hand, suit, onTurn),
            ),
        ],
      ),
    );
  }

  /// Буквата е червена в зона и зелена извън зона.
  Widget _buildName(Direction hand) {
    final zone = widget.board?.zone;
    final vulnerable =
        zone == Zones.all || zone == (Play.isNS(hand) ? Zones.ns : Zones.ew);
    return Row(
      spacing: 4,
      children: [
        Container(
          width: _metrics.nameHeight,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: vulnerable
                ? const Color(0xFFC62828)
                : const Color(0xFF2E7D32),
            borderRadius: BorderRadius.circular(4),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              const ['N', 'E', 'S', 'W'][hand.index],
              style: TextStyle(
                fontSize: _metrics.nameFont,
                height: 1.2,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
        ),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              hand.bgName,
              style: TextStyle(
                fontSize: _metrics.nameFont,
                height: 1.2,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSuit(Direction hand, Suit suit, bool onTurn) {
    final play = widget.play;
    final cards = [
      for (var rank = 12; rank >= 0; rank--)
        if (play.remaining[Deal.cardIndex(suit, rank)] == hand)
          Deal.cardIndex(suit, rank),
    ];
    final style = TextStyle(
      fontSize: _metrics.suitFont,
      height: 1.2,
      fontWeight: FontWeight.bold,
    );
    return Row(
      children: [
        SizedBox(
          width: _metrics.suitFont,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              suit.symbol,
              style: TextStyle(
                fontSize: _metrics.suitFont + 1,
                height: 1.2,
                color: suitColor(context, suit),
              ),
            ),
          ),
        ),
        // Само дългите цветове се смаляват.
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                if (cards.isEmpty) Text(' –', style: style),
                for (final card in cards)
                  _buildRank(card, style, onTurn && play.isLegal(card)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRank(int card, TextStyle style, bool legal) {
    final onPlay = widget.onPlay;
    final playable = legal && onPlay != null;
    final given = playable ? widget.given?.call(card) : null;
    final label = Container(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      decoration: given == null
          ? null
          : BoxDecoration(
              color:
                  (given == 0 ? positiveColor(context) : negativeColor(context))
                      .withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(3),
            ),
      child: Text(Deal.cardText(card).substring(1), style: style),
    );
    if (!playable) return label;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: ValueKey('table_$card'),
        behavior: HitTestBehavior.opaque,
        // За екранния четец са бутоните в ръката.
        excludeFromSemantics: true,
        onTap: () => onPlay(card),
        child: label,
      ),
    );
  }

  Widget _buildTrickCard(
    Direction hand,
    int card, {
    required bool flies,
    required bool wins,
  }) {
    final from = _metrics.hands[hand.index].center;
    final slot = _metrics.slots[hand.index];
    final winner = _metrics.hands[widget.play.leader.index].center;
    return TweenAnimationBuilder<double>(
      key: ValueKey('trick_$card'),
      tween: Tween(begin: flies ? 0 : 1, end: 1),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (context, flown, _) => AnimatedBuilder(
        animation: _collected,
        builder: (context, _) {
          final gone = _collected.value;
          final center = Offset.lerp(
            Offset.lerp(from, slot, flown),
            winner,
            gone,
          )!;
          return Positioned.fromRect(
            rect: Rect.fromCenter(
              center: center,
              width: _metrics.card.width,
              height: _metrics.card.height,
            ),
            child: IgnorePointer(
              child: Opacity(
                opacity: 1 - gone,
                child: Transform.scale(
                  scale: (1.2 - 0.2 * flown) * (1 - 0.5 * gone),
                  child: _buildFace(card, wins && flown == 1),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Картата е бяла и в тъмна тема.
  Widget _buildFace(int card, bool wins) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(
        color: wins ? _winner : const Color(0xFFD5DACF),
        width: wins ? 3 : 1,
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          Deal.cardText(card),
          style: TextStyle(
            fontSize: _metrics.cardFont,
            fontWeight: FontWeight.bold,
            color: suitColor(
              context,
              Suit.values[card ~/ 13],
              brightness: Brightness.light,
            ),
          ),
        ),
      ),
    ),
  );
}
