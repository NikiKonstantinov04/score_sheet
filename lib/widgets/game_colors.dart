import 'package:flutter/material.dart';

import '../models/models.dart';

/// Цветовете на резултатите и мастите – по-светли в тъмна тема, за да се четат.
Color _shade(BuildContext context, MaterialColor color, {int light = 700}) =>
    color[Theme.of(context).brightness == Brightness.dark ? 400 : light]!;

Color positiveColor(BuildContext context) => _shade(context, Colors.green);

/// Отрицателен резултат, паднали взятки и контра.
Color negativeColor(BuildContext context) => _shade(context, Colors.red);

Color redoubleColor(BuildContext context) => _shade(context, Colors.blue);

/// Число със знак: +4, -4, 0.
String signedText(int value) => value > 0 ? '+$value' : '$value';

/// Цвят според знака; null при 0.
Color? signColor(BuildContext context, int value) => value > 0
    ? positiveColor(context)
    : value < 0
    ? negativeColor(context)
    : null;

Color suitColor(BuildContext context, Suit suit) => switch (suit) {
  Suit.club => _shade(context, Colors.grey, light: 800),
  Suit.diamond => _shade(context, Colors.orange, light: 800),
  Suit.heart => _shade(context, Colors.red),
  Suit.spade || Suit.noTrump =>
    Theme.of(context).brightness == Brightness.dark
        ? Colors.white
        : Colors.black,
};
