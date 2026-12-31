import '../models/models.dart';
import 'scoring.dart';

/// Откъде идва разликата в IMP спрямо par на един борд.
class ImpBreakdown {
  /// Договорът при най-добра игра на всички спрямо par.
  final int contract;

  /// Подареното от атаката; null, ако тя не е известна.
  final int? lead;

  /// Останалото: разиграването и защитата.
  final int play;

  const ImpBreakdown({required this.contract, this.lead, required this.play});

  int get total => contract + (lead ?? 0) + play;

  /// Всички резултати са за NS: [possible] е за договора при най-добра игра,
  /// [afterLead] – след записаната атака, [actual] – записаният.
  ///
  /// IMP не се събират като точките, затова се смята с натрупване: всяка
  /// част е промяната в IMP спрямо par след нея и сборът винаги е точен.
  factory ImpBreakdown.of({
    required int par,
    required int possible,
    int? afterLead,
    required int actual,
  }) {
    final contract = scoreToImps(possible - par);
    final withLead = afterLead == null
        ? contract
        : scoreToImps(afterLead - par);
    return ImpBreakdown(
      contract: contract,
      lead: afterLead == null ? null : withLead - contract,
      play: scoreToImps(actual - par) - withLead,
    );
  }

  /// От гледна точка на другата линия.
  ImpBreakdown operator -() => ImpBreakdown(
    contract: -contract,
    lead: lead == null ? null : -lead!,
    play: -play,
  );
}

/// Резултатът на NS, ако декларантът на [game] вземе [tricks] взятки.
int nsScoreWith(Game game, int tricks) => game.isPassedOut
    ? 0
    : Game(
        board: game.board,
        contract: game.contract!,
        declarer: game.declarer!,
        tricksWon: tricks,
      ).nsScore;
