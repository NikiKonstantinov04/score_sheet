import 'dart:convert';

import 'package:file_picker/file_picker.dart';

import 'pbn.dart';

/// Пита за PBN файл и чете раздаванията от него. Връща null при отказ и при
/// грешка, за която [onError] е получил съобщение.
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
  if (import.deals.isEmpty) {
    onError('Във файла няма раздавания в PBN формат');
    return null;
  }
  return import;
}
