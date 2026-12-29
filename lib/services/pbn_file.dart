import 'dart:convert';

import 'package:file_picker/file_picker.dart';

import 'pbn.dart';

/// Пита за PBN файл и чете раздаванията и резултатите от него. Връща null при
/// отказ и при грешка, за която [onError] е получил съобщение.
Future<PbnImport?> pickPbnFile(void Function(String message) onError) async {
  final PbnImport import;
  try {
    // Разширението pbn няма MIME тип в Android, затова се показва всичко.
    final file = await FilePicker.pickFile();
    if (file == null) return null;
    // Истинските файлове са до няколкостотин KB.
    const maxBytes = 2 * 1024 * 1024;
    final tooBig = (await file.length() ?? 0) > maxBytes;
    final bytes = tooBig ? null : await file.readAsBytes();
    // Размерът невинаги е известен предварително.
    if (bytes == null || bytes.length > maxBytes) {
      onError('Файлът е твърде голям за PBN');
      return null;
    }
    import = parsePbn(utf8.decode(bytes, allowMalformed: true));
  } catch (e) {
    onError('Файлът не може да се прочете: $e');
    return null;
  }
  if (import.deals.isEmpty &&
      import.results.isEmpty &&
      import.otherZone.isEmpty &&
      import.ambiguous.isEmpty) {
    onError('Във файла няма раздавания в PBN формат');
    return null;
  }
  return import;
}

/// Пита къде да се запише [text] като PBN файл с име [name]. Връща false при
/// отказ и при грешка, за която [onError] е получил съобщение.
Future<bool> savePbnFile(
  String text,
  String name,
  void Function(String message) onError,
) async {
  try {
    final uri = await FilePicker.saveFile(
      // Името на мача обикновено има час, а „:“ не е позволено в Windows.
      fileName: '${name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '-')}.pbn',
      bytes: utf8.encode(text),
      windowsOptions: const WindowsOptions(saveExtensions: ['pbn']),
    );
    return uri != null;
  } catch (e) {
    onError('Файлът не може да се запише: $e');
    return false;
  }
}
