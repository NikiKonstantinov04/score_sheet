import 'package:flutter/material.dart';

import '../models/models.dart';
import '../scoring/scoring.dart';
import '../services/storage_service.dart';
import '../widgets/game_colors.dart';
import 'match_screen.dart';

/// Отваря запазен мач; приключва, когато екранът на мача се затвори.
Future<void> openSavedMatch(BuildContext context, SavedMatchInfo info) async {
  void showMessage(String text) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  final MatchMode mode;
  Match? singleMatch;
  Match? table1;
  Match? table2;
  var adjustments = const TeamAdjustments();
  try {
    final data = await StorageService.loadMatchData(info.id);
    if (data == null) {
      showMessage('Мачът не е намерен');
      return;
    }
    mode = MatchMode.values.byName(data['mode'] as String);
    if (mode == MatchMode.singleTable) {
      singleMatch = Match.fromJson(data['singleMatch'] as Map<String, dynamic>);
    } else {
      table1 = Match.fromJson(data['table1'] as Map<String, dynamic>);
      table2 = Match.fromJson(data['table2'] as Map<String, dynamic>);
      adjustments = TeamAdjustments.fromJson(
        data['adjustments'] as Map<String, dynamic>?,
      );
    }
  } catch (_) {
    showMessage('Мачът е повреден и не може да се отвори');
    return;
  }

  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => MatchScreen(
        mode: mode,
        existingSingleMatch: singleMatch,
        existingTable1: table1,
        existingTable2: table2,
        existingAdjustments: adjustments,
        savedMatchId: info.id,
        savedMatchName: info.name,
      ),
    ),
  );
  // „Върни“ за изтрит борд важи само в мача.
  if (context.mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
}

/// „Каре • 12 борда“.
String savedMatchSummary(SavedMatchInfo info) {
  final mode = info.mode == MatchMode.singleTable ? 'Каре' : 'Отборно';
  final boards = info.boards ?? 0;
  return '$mode • $boards ${boards == 1 ? 'борд' : 'борда'}';
}

/// За кого е резултатът на мача.
String savedMatchSide(SavedMatchInfo info) =>
    info.mode == MatchMode.singleTable ? 'IMP NS' : 'IMP A';

class LoadMatchScreen extends StatefulWidget {
  const LoadMatchScreen({super.key});

  @override
  State<LoadMatchScreen> createState() => _LoadMatchScreenState();
}

class _LoadMatchScreenState extends State<LoadMatchScreen> {
  static const _months = [
    'Януари',
    'Февруари',
    'Март',
    'Април',
    'Май',
    'Юни',
    'Юли',
    'Август',
    'Септември',
    'Октомври',
    'Ноември',
    'Декември',
  ];

  List<SavedMatchInfo>? _matches;
  MatchMode? _filter; // null = всички

  @override
  void initState() {
    super.initState();
    _loadMatches();
  }

  Future<void> _loadMatches() async {
    final matches = await StorageService.getAllSavedMatches();
    if (!mounted) return;
    setState(() => _matches = matches);
  }

  Future<void> _openMatch(SavedMatchInfo info) async {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await openSavedMatch(context, info);
    // Името, датата и резултатът може да са други.
    await _loadMatches();
  }

  Future<void> _renameMatch(SavedMatchInfo info) async {
    final name = await askMatchName(context, info.name);
    if (name == null) return;
    await StorageService.renameMatch(info.id, name);
    await _loadMatches();
  }

  Future<void> _deleteMatch(SavedMatchInfo info) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Изтриване на мач'),
        content: Text('Сигурни ли сте, че искате да изтриете "${info.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отказ'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Изтрий'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    final entry = await StorageService.deleteMatch(info.id);
    await _loadMatches();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Мачът "${info.name}" е изтрит'),
          duration: const Duration(seconds: 6),
          persist: false,
          action: entry == null
              ? null
              : SnackBarAction(
                  label: 'Върни',
                  onPressed: () async {
                    await StorageService.restoreMatch(info.id, entry);
                    await _loadMatches();
                  },
                ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final matches = _matches;
    return Scaffold(
      appBar: AppBar(title: const Text('Запазени мачове'), centerTitle: true),
      body: SafeArea(
        child: matches == null
            ? const Center(child: CircularProgressIndicator())
            : matches.isEmpty
            ? _buildEmpty()
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 700),
                  child: _buildList(matches),
                ),
              ),
      ),
    );
  }

  Widget _buildEmpty() {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.folder_open,
            size: 64,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text('Няма запазени мачове', style: theme.textTheme.titleMedium),
        ],
      ),
    );
  }

  Widget _buildList(List<SavedMatchInfo> all) {
    final readable = all.where((info) => !info.isCorrupt);
    // Филтърът има смисъл само ако има мачове и от двата режима.
    final mixed = {for (final info in readable) info.mode}.length > 1;
    final filter = mixed ? _filter : null;

    final items = <Widget>[];
    String? group;
    for (final info in [
      ...readable.where((info) => filter == null || info.mode == filter),
      if (filter == null) ...all.where((info) => info.isCorrupt),
    ]) {
      final title = info.isCorrupt
          ? 'Повредени'
          : '${_months[info.savedAt.month - 1]} ${info.savedAt.year}';
      if (title != group) {
        items.add(_buildGroupTitle(title));
        group = title;
      }
      items.add(_buildMatch(info));
    }

    return Column(
      children: [
        if (mixed)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<MatchMode?>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: null, label: Text('Всички')),
                  ButtonSegment(
                    value: MatchMode.singleTable,
                    label: Text('Каре'),
                  ),
                  ButtonSegment(
                    value: MatchMode.teamMatch,
                    label: Text('Отборно'),
                  ),
                ],
                selected: {filter},
                onSelectionChanged: (selection) =>
                    setState(() => _filter = selection.first),
              ),
            ),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            itemCount: items.length,
            itemBuilder: (context, index) => items[index],
          ),
        ),
      ],
    );
  }

  Widget _buildGroupTitle(String title) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildMatch(SavedMatchInfo info) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final date = info.savedAt;
    final imps = info.imps;

    return Dismissible(
      key: Key(info.id),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.only(right: 20),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(Icons.delete_outline, color: colors.onErrorContainer),
      ),
      // Списъкът се презарежда след изтриване; при „Отказ“ редът си остава.
      confirmDismiss: (_) async {
        await _deleteMatch(info);
        return false;
      },
      child: Card(
        elevation: 0,
        color: colors.surfaceContainerLowest,
        margin: const EdgeInsets.symmetric(vertical: 3),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outlineVariant),
        ),
        child: InkWell(
          onTap: () => _openMatch(info),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
            child: Row(
              children: [
                Icon(
                  info.isCorrupt
                      ? Icons.error_outline
                      : info.mode == MatchMode.singleTable
                      ? Icons.table_restaurant
                      : Icons.groups,
                  color: info.isCorrupt ? colors.error : colors.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        info.isCorrupt
                            ? 'Не може да се отвори – само изтриване'
                            : '${savedMatchSummary(info)} • '
                                  '${date.day}.${date.month}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (imps != null) ...[
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        signedText(imps),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: signColor(context, imps),
                        ),
                      ),
                      Text(
                        savedMatchSide(info),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
                PopupMenuButton<VoidCallback>(
                  tooltip: 'Още действия',
                  onSelected: (action) => action(),
                  itemBuilder: (context) => [
                    if (!info.isCorrupt)
                      PopupMenuItem(
                        value: () => _renameMatch(info),
                        child: const Text('Преименувай'),
                      ),
                    PopupMenuItem(
                      value: () => _deleteMatch(info),
                      child: const Text('Изтрий'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
