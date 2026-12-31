import 'enums.dart';
import 'board.dart';
import 'contract.dart';
import 'bid.dart';
import 'deal.dart';
import 'play.dart';

/// Игра (раздаване) – съдържа борд, договор, декларант и брой взети взятки.
class Game {
  final Board board;
  final Contract? contract; // null при четири паса
  final Direction? declarer; // null при четири паса
  final int tricksWon;
  final int? hcp; // оньорни точки на линията (само за каре)
  final List<Bid> bidding;
  final Deal? deal; // картите, ако са въведени за double dummy анализ
  final int? lead; // атаката като Deal.cardIndex, ако е въведена

  /// Записаното разиграване: картите като Deal.cardIndex по реда на игра.
  /// Важи за [deal], декларанта и коза; празно, ако няма такова.
  final List<int> play;

  /// Бележка за разговора след мача; остава само на устройството.
  final String note;

  /// Отбелязан „За обсъждане“.
  final bool discuss;

  Game({
    required this.board,
    required Contract this.contract,
    required Direction this.declarer,
    required this.tricksWon,
    this.hcp,
    this.bidding = const [],
    this.deal,
    this.lead,
    this.play = const [],
    this.note = '',
    this.discuss = false,
  }) {
    if (tricksWon < 0 || tricksWon > 13) {
      throw ArgumentError('Броят взети взятки трябва да е между 0 и 13.');
    }
  }

  /// Борд с четири паса – без договор и декларант, 0 точки.
  Game.passedOut({
    required this.board,
    this.hcp,
    this.bidding = const [],
    this.deal,
    this.note = '',
    this.discuss = false,
  }) : contract = null,
       declarer = null,
       lead = null,
       play = const [],
       tricksWon = 0;

  /// Същата игра с други карти; разиграването важи само за старите.
  Game withDeal(Deal? deal) =>
      _copy(deal: deal, play: deal == this.deal ? play : const []);

  /// Същата игра с друго записано разиграване.
  Game withPlay(List<int> play) => _copy(deal: deal, play: play);

  /// Същата игра с бележката и отметката на [other] – предишния запис на
  /// борда, когато резултатът идва от QR код или файл.
  Game withNoteOf(Game? other) => other == null
      ? this
      : _copy(deal: deal, play: play, note: other.note, discuss: other.discuss);

  Game _copy({
    required Deal? deal,
    required List<int> play,
    String? note,
    bool? discuss,
  }) => isPassedOut
      ? Game.passedOut(
          board: board,
          hcp: hcp,
          bidding: bidding,
          deal: deal,
          note: note ?? this.note,
          discuss: discuss ?? this.discuss,
        )
      : Game(
          board: board,
          contract: contract!,
          declarer: declarer!,
          tricksWon: tricksWon,
          hcp: hcp,
          bidding: bidding,
          deal: deal,
          lead: lead,
          play: play,
          note: note ?? this.note,
          discuss: discuss ?? this.discuss,
        );

  /// Кой атакува – играчът отляво на [declarer].
  static Direction leaderFor(Direction declarer) =>
      Direction.values[(declarer.index + 1) % 4];

  /// Всички са казали пас.
  bool get isPassedOut => contract == null;

  /// Изчислява резултата в точки (положителен за страната на декларанта).
  /// Използва стандартния бридж скоринг.
  int get score => _calculateScore();

  /// Резултатът от гледна точка на NS.
  int get nsScore => declarer == Direction.north || declarer == Direction.south
      ? score
      : -score;

  int _calculateScore() {
    final contract = this.contract;
    if (contract == null) return 0;

    final level = contract.level;
    final suit = contract.suit;
    final doubled = contract.doubled;
    final redoubled = contract.redoubled;

    // Необходими взятки за изпълнение на договора = 6 + ниво
    final requiredTricks = 6 + level;
    final tricksDifference = tricksWon - requiredTricks;

    if (tricksDifference >= 0) {
      // Изпълнен договор
      return _scoreMadeContract(
        level,
        suit,
        doubled,
        redoubled,
        tricksDifference,
      );
    } else {
      // Паднал договор (неизпълнен)
      return _scoreDefeatedContract(
        doubled: doubled,
        redoubled: redoubled,
        undertricks: -tricksDifference,
        vulnerable: _isDeclarerVulnerable(),
      );
    }
  }

  /// Изчислява резултата при изпълнен договор.
  int _scoreMadeContract(
    int level,
    Suit suit,
    bool doubled,
    bool redoubled,
    int overtricks,
  ) {
    // Базова точкова стойност за всяка взятка от нивото.
    int basePointsPerTrick;
    switch (suit) {
      case Suit.club:
      case Suit.diamond:
        basePointsPerTrick = 20;
        break;
      case Suit.heart:
      case Suit.spade:
        basePointsPerTrick = 30;
        break;
      case Suit.noTrump:
        // Първа взятка 40, следващите 30
        basePointsPerTrick = 30; // ще коригираме за първата
        break;
    }

    // Точки за договора (без бонуси)
    int contractPoints;
    if (suit == Suit.noTrump) {
      // Без коз: първа взятка 40, останалите 30
      contractPoints = 40 + (level - 1) * 30;
    } else {
      contractPoints = level * basePointsPerTrick;
    }

    // Прилагане на контра/реконтра върху базовите точки
    if (doubled) {
      contractPoints *= 2;
    } else if (redoubled) {
      contractPoints *= 4;
    }

    // Бонус за гейм (ако базовите точки >= 100)
    int gameBonus = 0;
    if (contractPoints >= 100) {
      gameBonus = _isDeclarerVulnerable() ? 500 : 300;
    } else {
      // Частичен резултат
      gameBonus = 50;
    }

    // Бонус за шлем (малък шлем: 12 взятки, голям шлем: 13)
    int slamBonus = 0;
    if (level == 6) {
      slamBonus = _isDeclarerVulnerable() ? 750 : 500;
    } else if (level == 7) {
      slamBonus = _isDeclarerVulnerable() ? 1500 : 1000;
    }

    // Бонус за обявен контра или реконтра
    int insultBonus = 0;
    if (doubled) {
      insultBonus = 50;
    } else if (redoubled) {
      insultBonus = 100;
    }

    // Точки за надвишени взятки
    int overtrickPoints;
    if (doubled) {
      overtrickPoints = overtricks * (_isDeclarerVulnerable() ? 200 : 100);
    } else if (redoubled) {
      overtrickPoints = overtricks * (_isDeclarerVulnerable() ? 400 : 200);
    } else {
      // Без контра/реконтра
      overtrickPoints = overtricks * basePointsPerTrick;
    }

    return contractPoints +
        gameBonus +
        slamBonus +
        insultBonus +
        overtrickPoints;
  }

  /// Изчислява резултата при паднал договор (отрицателен за декларанта).
  int _scoreDefeatedContract({
    required bool doubled,
    required bool redoubled,
    required int undertricks,
    required bool vulnerable,
  }) {
    // Стойности на наказанието за всяка паднала взятка според уязвимостта и контра/реконтра.
    // Използваме списък от степени: [1-ва, 2-ра, 3-та, 4-та+]
    List<int> penaltySteps;

    if (!doubled && !redoubled) {
      // Без контра/реконтра
      penaltySteps = vulnerable ? [100, 100, 100, 100] : [50, 50, 50, 50];
    } else if (doubled) {
      // Контра
      penaltySteps = vulnerable
          ? [200, 300, 300, 300] // 1-ва=200, всяка следваща=300
          : [100, 200, 200, 300]; // 1-ва=100, 2-ра=200, 3-та=200, 4-та+=300
    } else {
      // Реконтра (удвоява контра)
      penaltySteps = vulnerable
          ? [400, 600, 600, 600] // 1-ва=400, всяка следваща=600
          : [200, 400, 400, 600];
    }

    int totalPenalty = 0;
    for (int i = 0; i < undertricks; i++) {
      int stepIndex = i < 3
          ? i
          : 3; // 0->1-ва, 1->2-ра, 2->3-та, 3->4-та и следващи
      totalPenalty += penaltySteps[stepIndex];
    }

    return -totalPenalty;
  }

  /// Проверява дали декларантът е уязвим според зоната на борда.
  bool _isDeclarerVulnerable() {
    final isNS = (declarer == Direction.north || declarer == Direction.south);
    final zone = board.zone;

    if (zone == Zones.all) return true;
    if (zone == Zones.none) return false;
    if (zone == Zones.ns && isNS) return true;
    if (zone == Zones.ew && !isNS) return true;
    return false;
  }

  ///Метод за записване и четене в паметта на устройството
  Map<String, dynamic> toJson() => {
    'boardNumber': board.number,
    if (isPassedOut)
      'passedOut': true
    else ...{
      'contract': contract!.toJson(),
      'declarer': declarer!.name,
      'tricksWon': tricksWon,
    },
    'hcp': hcp,
    if (bidding.isNotEmpty) 'bidding': bidding.map((b) => b.toJson()).toList(),
    if (deal != null) 'deal': deal!.toPbn(),
    'lead': ?lead,
    if (play.isNotEmpty) 'play': play,
    if (note.isNotEmpty) 'note': note,
    if (discuss) 'discuss': true,
  };

  factory Game.fromJson(Map<String, dynamic> json) {
    final board = Board.auto(json['boardNumber'] as int);
    final hcp = json['hcp'] as int?;
    final bidding = (json['bidding'] as List<dynamic>? ?? [])
        .map((b) => Bid.fromJson(b as Map<String, dynamic>))
        .toList();
    final deal = Deal.tryParse(json['deal']);
    // Старите записи нямат и тези полета.
    final note = json['note'] as String? ?? '';
    final discuss = json['discuss'] as bool? ?? false;

    // Старите записи нямат това поле – те винаги имат договор.
    if (json['passedOut'] as bool? ?? false) {
      return Game.passedOut(
        board: board,
        hcp: hcp,
        bidding: bidding,
        deal: deal,
        note: note,
        discuss: discuss,
      );
    }

    final contract = Contract.fromJson(
      json['contract'] as Map<String, dynamic>,
    );
    final declarer = Direction.values.byName(json['declarer'] as String);
    return Game(
      board: board,
      contract: contract,
      declarer: declarer,
      tricksWon: json['tricksWon'] as int,
      hcp: hcp,
      bidding: bidding,
      deal: deal,
      // Старите записи нямат това поле; невъзможна карта се пропуска.
      lead: switch (json['lead']) {
        final int card when card >= 0 && card < 52 => card,
        _ => null,
      },
      // И това поле го няма в старите записи.
      play: Play.validCards(
        json['play'],
        deal: deal,
        contract: contract,
        declarer: declarer,
      ),
      note: note,
      discuss: discuss,
    );
  }
}
