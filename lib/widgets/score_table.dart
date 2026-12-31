import 'package:flutter/material.dart';

import 'game_colors.dart';

/// Ред от [ScoreTable].
class ScoreRow {
  final int number;
  final int? imp; // null – бордът не е изигран на двете маси

  /// Присъден резултат; отбелязва се със звездичка до IMP.
  final bool awarded;

  /// По една клетка за всяка колона от [ScoreTable.columns].
  final List<Widget> cells;

  /// Надпис и стойност; надписите са едни и същи за всички редове.
  final List<(String, String)> details;

  const ScoreRow({
    required this.number,
    required this.imp,
    this.awarded = false,
    required this.cells,
    required this.details,
  });
}

/// Резултатите по бордове с IMP веднага след номера. На телефон подробностите
/// се отварят с докосване на реда, а в широк прозорец са отделни колони.
class ScoreTable extends StatefulWidget {
  final String impLabel;
  final List<String> columns;
  final List<ScoreRow> rows;

  const ScoreTable({
    super.key,
    required this.impLabel,
    required this.columns,
    required this.rows,
  });

  @override
  State<ScoreTable> createState() => _ScoreTableState();
}

class _ScoreTableState extends State<ScoreTable>
    with AutomaticKeepAliveClientMixin {
  // Отворените редове се помнят при скролване и при смяна на раздела.
  @override
  bool get wantKeepAlive => true;

  final _open = <int>{};

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: colors.surfaceContainerLowest,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 600;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(wide),
              for (final row in widget.rows) ...[
                Divider(height: 1, color: colors.outlineVariant),
                _buildRow(row, wide),
              ],
            ],
          );
        },
      ),
    );
  }

  /// Дългото се смалява, за да остане всеки борд на един ред.
  Widget _cell(Widget child, Alignment alignment) =>
      FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: child);

  Widget _line({
    required Widget number,
    required Widget imp,
    required List<Widget> cells,
    required List<Widget> details,
    required Widget? trailing,
  }) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 48),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        spacing: 12,
        children: [
          SizedBox(width: 36, child: _cell(number, Alignment.centerLeft)),
          SizedBox(width: 56, child: _cell(imp, Alignment.centerRight)),
          for (final cell in cells)
            Expanded(child: _cell(cell, Alignment.centerLeft)),
          for (final detail in details)
            Expanded(child: _cell(detail, Alignment.centerRight)),
          ?trailing,
        ],
      ),
    ),
  );

  Widget _buildHeader(bool wide) {
    const bold = TextStyle(fontWeight: FontWeight.bold);
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest
          .withValues(alpha: 0.6),
      child: _line(
        number: const Text('Борд', style: bold),
        imp: Text(widget.impLabel, style: bold),
        cells: [for (final column in widget.columns) Text(column, style: bold)],
        details: [
          if (wide && widget.rows.isNotEmpty)
            for (final (label, _) in widget.rows.first.details)
              Text(label, style: bold),
        ],
        trailing: wide ? null : const SizedBox(width: 24),
      ),
    );
  }

  Widget _buildRow(ScoreRow row, bool wide) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final open = _open.contains(row.number);
    final imp = row.imp;

    final line = _line(
      number: Text(
        '${row.number}',
        style: theme.textTheme.titleMedium?.copyWith(color: muted),
      ),
      imp: Text(
        imp == null ? '--' : '${signedText(imp)}${row.awarded ? '*' : ''}',
        semanticsLabel: imp != null && row.awarded
            ? '${signedText(imp)}, служебен'
            : null,
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.bold,
          color: imp == null ? muted : signColor(context, imp),
        ),
      ),
      cells: row.cells,
      details: [
        if (wide)
          for (final (_, value) in row.details) Text(value),
      ],
      trailing: wide
          ? null
          : Icon(open ? Icons.expand_less : Icons.expand_more, color: muted),
    );
    if (wide) return line;

    return Semantics(
      button: true,
      expanded: open,
      child: InkWell(
        key: ValueKey('result_${row.number}'),
        onTap: () => setState(
          () => open ? _open.remove(row.number) : _open.add(row.number),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            line,
            if (open)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    for (final (label, value) in row.details)
                      Text.rich(
                        TextSpan(
                          text: '$label: ',
                          style: TextStyle(color: muted),
                          children: [
                            TextSpan(
                              text: value,
                              style: TextStyle(
                                color: theme.colorScheme.onSurface,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
