import 'board.dart';

/// Служебните промени в отборен мач: присъдени бордове и корекции във VP.
class TeamAdjustments {
  /// Присъденият IMP за отбор A по номер на борд; за отбор B е обратният.
  final Map<int, int> imps;

  /// Добавят се към победните точки на своя отбор; наказанието е
  /// отрицателно. Другият отбор не получава разликата.
  final double vpA;
  final double vpB;

  const TeamAdjustments({this.imps = const {}, this.vpA = 0, this.vpB = 0});

  /// Най-много IMP за борд, както в таблицата.
  static const maxImps = 24;

  /// Най-голямата корекция; повече VP в един мач няма.
  static const maxVp = 20.0;

  bool get isEmpty => imps.isEmpty && vpA == 0 && vpB == 0;

  Map<String, dynamic> toJson() => {
    if (imps.isNotEmpty)
      'imps': {
        for (final MapEntry(:key, :value) in imps.entries) '$key': value,
      },
    if (vpA != 0) 'vpA': vpA,
    if (vpB != 0) 'vpB': vpB,
  };

  /// Старите записи са без служебни промени ([json] е null). Повредените дават
  /// грешка, а не друг резултат на мача.
  factory TeamAdjustments.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const TeamAdjustments();
    final imps = {
      for (final MapEntry(:key, :value)
          in (json['imps'] as Map<String, dynamic>? ?? const {}).entries)
        int.parse(key): value as int,
    };
    final vpA = (json['vpA'] as num? ?? 0).toDouble();
    final vpB = (json['vpB'] as num? ?? 0).toDouble();
    if (imps.keys.any((board) => board < 1 || board > Board.maxNumber) ||
        imps.values.any((imp) => imp.abs() > maxImps) ||
        !(vpA.abs() <= maxVp && vpB.abs() <= maxVp)) {
      throw const FormatException('Невъзможен служебен резултат');
    }
    return TeamAdjustments(imps: imps, vpA: vpA, vpB: vpB);
  }
}
