import 'package:flutter/material.dart';

import '../scoring/scoring.dart';
import '../services/storage_service.dart';
import '../services/theme_service.dart';
import '../widgets/game_colors.dart';
import 'load_match_screen.dart';
import 'match_screen.dart';
import 'play_setup_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<SavedMatchInfo> _matches = const [];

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

  /// Отваря екран и после обновява последния мач и броя на запазените.
  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (context) => screen));
    if (!mounted) return;
    // „Върни“ за изтрит мач или борд важи само в отворения екран.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await _loadMatches();
  }

  Future<void> _continue(SavedMatchInfo info) async {
    await openSavedMatch(context, info);
    await _loadMatches();
  }

  @override
  Widget build(BuildContext context) {
    final last = _matches.where((info) => !info.isCorrupt).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Bridge Scorer',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [_buildThemeMenu()],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (last != null) _buildContinue(last),
                  _buildLabel('Нов мач'),
                  _buildTile(
                    icon: Icons.table_restaurant,
                    title: 'Каре',
                    subtitle: 'Една маса • HCP задължения',
                    large: true,
                    onTap: () =>
                        _open(const MatchScreen(mode: MatchMode.singleTable)),
                  ),
                  _buildTile(
                    icon: Icons.groups,
                    title: 'Отборно',
                    subtitle: 'Две маси • Сравнение на резултати',
                    large: true,
                    onTap: () =>
                        _open(const MatchScreen(mode: MatchMode.teamMatch)),
                  ),
                  _buildLabel('Друго'),
                  _buildTile(
                    icon: Icons.folder_open,
                    title: 'Запазени мачове',
                    count: _matches.length,
                    onTap: () => _open(const LoadMatchScreen()),
                  ),
                  _buildTile(
                    icon: Icons.psychology_outlined,
                    title: 'Разиграй раздаване',
                    subtitle: 'Карта по карта с анализ (DDS)',
                    onTap: () => _open(const PlaySetupScreen()),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildThemeMenu() => ValueListenableBuilder<ThemeMode>(
    valueListenable: ThemeService.themeMode,
    builder: (context, current, _) => PopupMenuButton<ThemeMode>(
      tooltip: 'Тема',
      icon: Icon(switch (current) {
        ThemeMode.system => Icons.brightness_auto,
        ThemeMode.light => Icons.light_mode,
        ThemeMode.dark => Icons.dark_mode,
      }),
      onSelected: ThemeService.setThemeMode,
      itemBuilder: (context) => [
        for (final (mode, text) in const [
          (ThemeMode.system, 'Системна тема'),
          (ThemeMode.light, 'Светла тема'),
          (ThemeMode.dark, 'Тъмна тема'),
        ])
          CheckedPopupMenuItem(
            value: mode,
            checked: mode == current,
            child: Text(text),
          ),
      ],
    ),
  );

  Widget _buildLabel(String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  /// Последно промененият мач с резултата му.
  Widget _buildContinue(SavedMatchInfo info) {
    final theme = Theme.of(context);
    final foreground = theme.colorScheme.onPrimaryContainer;
    final imps = info.imps;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: theme.colorScheme.primaryContainer,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _continue(info),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Продължи последния мач',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: foreground,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      info.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: foreground,
                      ),
                    ),
                    Text(
                      savedMatchSummary(info),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: foreground,
                      ),
                    ),
                  ],
                ),
              ),
              if (imps != null) ...[
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      signedText(imps),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: foreground,
                      ),
                    ),
                    Text(
                      savedMatchSide(info),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: foreground,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, color: foreground),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTile({
    required IconData icon,
    required String title,
    String? subtitle,
    int count = 0,
    bool large = false,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: colors.surfaceContainerLowest,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: large ? 16 : 8,
          ),
          child: Row(
            children: [
              Icon(icon, size: large ? 36 : 24, color: colors.primary),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: large
                          ? theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            )
                          : theme.textTheme.titleMedium,
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (count > 0) Text('$count', style: theme.textTheme.titleMedium),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
