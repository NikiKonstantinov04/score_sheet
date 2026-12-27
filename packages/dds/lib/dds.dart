/// Double dummy анализ на раздаване с DDS 2.9.0.
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';

@Native<Int32 Function(Pointer<Utf8>, Int32, Int32, Pointer<Int32>)>(
  symbol: 'bridge_dds_analyse',
)
external int _analyse(
  Pointer<Utf8> deal,
  int dealer,
  int vulnerable,
  Pointer<Int32> out,
);

@Native<
  Int32 Function(
    Pointer<Utf8>,
    Int32,
    Int32,
    Pointer<Int32>,
    Int32,
    Pointer<Int32>,
  )
>(symbol: 'bridge_dds_cards')
external int _cards(
  Pointer<Utf8> deal,
  int trump,
  int first,
  Pointer<Int32> trick,
  int played,
  Pointer<Int32> out,
);

/// Par договор с кодовете на DDS.
typedef DdsParContract = ({
  int undertricks, // 0 = изпълнен договор
  int overtricks,
  int level,
  int denom, // 0 = NT, 1 = ♠, 2 = ♥, 3 = ♦, 4 = ♣
  int seats, // 0 = N, 1 = E, 2 = S, 3 = W, 4 = NS, 5 = EW
});

typedef DdsResult = ({
  /// Взятки [strain * 4 + ръка]; strain = ♠, ♥, ♦, ♣, NT; ръка = N, E, S, W.
  List<int> tricks,

  /// От гледна точка на NS.
  int parScore,
  List<DdsParContract> parContracts,
});

/// Синхронно и бавно – извиквай го в отделен isolate.
///
/// [pbn] – напр. `N:QJ6.K652.J85.T98 873.J97.AT764.Q4 …`, цветовете са ♠♥♦♣.
/// [dealer] – 0 = N, 1 = E, 2 = S, 3 = W.
/// [vulnerable] – 0 = никой, 1 = всички, 2 = NS, 3 = EW.
DdsResult analyseDeal(
  String pbn, {
  required int dealer,
  required int vulnerable,
}) => using((arena) {
  final out = arena<Int32>(72);
  final code = _analyse(
    pbn.toNativeUtf8(allocator: arena),
    dealer,
    vulnerable,
    out,
  );
  if (code != 1) throw StateError('DDS върна грешка $code.');

  return (
    tricks: [for (var i = 0; i < 20; i++) out[i]],
    parScore: out[20],
    parContracts: [
      for (var i = 22; i < 22 + out[21] * 5; i += 5)
        (
          undertricks: out[i],
          overtricks: out[i + 1],
          level: out[i + 2],
          denom: out[i + 3],
          seats: out[i + 4],
        ),
    ],
  );
});

/// Взятките, които страната на ход ще вземе след всяка позволена карта, заедно
/// с текущата взятка: [цвят * 13 + ранг], цветовете са ♠♥♦♣, ранг 0 = двойка;
/// −1 за карта, която не може да се играе.
/// Синхронно и бавно – извиквай го в отделен isolate.
///
/// [pbn] – останалите карти, без тези в [trick].
/// [trump] – 0 = ♠, 1 = ♥, 2 = ♦, 3 = ♣, 4 = NT.
/// [first] – кой е започнал текущата взятка: 0 = N, 1 = E, 2 = S, 3 = W.
/// [trick] – изиграните в нея карти, със същите индекси като резултата.
List<int> analyseCards(
  String pbn, {
  required int trump,
  required int first,
  List<int> trick = const [],
}) => using((arena) {
  final played = arena<Int32>(3);
  for (final (i, card) in trick.indexed) {
    played[i] = card;
  }
  final out = arena<Int32>(52);
  final code = _cards(
    pbn.toNativeUtf8(allocator: arena),
    trump,
    first,
    played,
    trick.length,
    out,
  );
  if (code != 1) throw StateError('DDS върна грешка $code.');
  return [for (var i = 0; i < 52; i++) out[i]];
});
