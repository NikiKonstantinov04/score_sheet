import 'dart:math';

import 'package:flutter/material.dart';

/// Подредба за широк екран: масата е точно в средата, а от двете ѝ страни има
/// еднакво широки колони, прилепени към нея. Така масата не се мести между
/// избора на договор и разиграването.
class TableLayout extends StatelessWidget {
  /// От тази ширина и височина нататък има място за три колони.
  static bool fits(BoxConstraints constraints) =>
      constraints.maxWidth >= 1280 && constraints.maxHeight >= 480;

  static const _gap = 24.0;
  static const _minSide = 300.0;
  static const _maxSide = 420.0;

  final Widget left;
  final Widget table;
  final Widget right;

  /// Ширина към височина на [table].
  final double aspectRatio;

  const TableLayout({
    super.key,
    required this.left,
    required this.table,
    required this.right,
    this.aspectRatio = 1,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: _gap,
      children: [
        _side(Alignment.topRight, left),
        SizedBox(
          width: min(
            constraints.maxHeight * aspectRatio,
            constraints.maxWidth - 2 * (_minSide + _gap),
          ),
          child: FittedBox(alignment: Alignment.topCenter, child: table),
        ),
        _side(Alignment.topLeft, right),
      ],
    ),
  );

  Widget _side(Alignment alignment, Widget child) => Expanded(
    child: Align(
      alignment: alignment,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxSide),
        child: child,
      ),
    ),
  );
}
