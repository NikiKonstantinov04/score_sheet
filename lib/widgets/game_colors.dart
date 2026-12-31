import 'package:flutter/material.dart';

import '../models/models.dart';

/// Шрифтът със знаците на боите. Без него Android ги рисува като емоджита и не
/// спазва цвета на текста. Подава се на темата и на стиловете без шрифт.
///
/// „sans-serif“ е системният шрифт на Android и трябва да е пръв: „Roboto“ може
/// да не се намира по име и тогава буквите и цифрите идват от различни шрифтове.
const suitFonts = ['sans-serif', 'Suits'];

/// Цветовете на резултатите и мастите – по-светли в тъмна тема, за да се четат.
Color _shade(BuildContext context, MaterialColor color, {int light = 700}) =>
    color[Theme.of(context).brightness == Brightness.dark ? 400 : light]!;

Color positiveColor(BuildContext context) =>
    _shade(context, Colors.green, light: 800);

/// Отрицателен резултат, паднали взятки и контра.
Color negativeColor(BuildContext context) => _shade(context, Colors.red);

Color redoubleColor(BuildContext context) => _shade(context, Colors.blue);

/// Число със знак: +4, -4, 0.
String signedText(int value) => value > 0 ? '+$value' : '$value';

/// Победни точки със знак: +1.00, -0.50.
String signedVpText(double value) =>
    '${value > 0 ? '+' : ''}${value.toStringAsFixed(2)}';

/// Цвят според знака; null при 0.
Color? signColor(BuildContext context, int value) => value > 0
    ? positiveColor(context)
    : value < 0
    ? negativeColor(context)
    : null;

/// [brightness] е за карта, която е бяла и в тъмна тема.
Color suitColor(BuildContext context, Suit suit, {Brightness? brightness}) {
  final dark = (brightness ?? Theme.of(context).brightness) == Brightness.dark;
  return switch (suit) {
    Suit.club => dark ? Colors.grey.shade400 : Colors.grey.shade800,
    // По-тъмно от Colors.orange, за да се чете върху светъл фон (4,5:1).
    Suit.diamond => dark ? Colors.orange.shade400 : const Color(0xFFBF4800),
    Suit.heart => dark ? Colors.red.shade400 : Colors.red.shade700,
    Suit.spade || Suit.noTrump => dark ? Colors.white : Colors.black,
  };
}
