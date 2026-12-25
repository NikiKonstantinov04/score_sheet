import 'package:flutter/services.dart';

/// Enter от основната или от цифровата клавиатура.
bool isEnter(KeyEvent event) =>
    event.logicalKey == LogicalKeyboardKey.enter ||
    event.logicalKey == LogicalKeyboardKey.numpadEnter;
