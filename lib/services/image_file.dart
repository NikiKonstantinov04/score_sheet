import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

/// Отваря менюто на системата за споделяне на PNG картинка. Името е на
/// латиница, защото някои програми не приемат друго.
Future<void> sharePng(Uint8List bytes, int boardNumber) =>
    SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'image/png')],
        fileNameOverrides: ['board-$boardNumber.png'],
      ),
    );

/// Пита къде да се запише картинката; връща false при отказ.
Future<bool> savePng(Uint8List bytes, int boardNumber) async {
  final uri = await FilePicker.saveFile(
    fileName: 'Борд $boardNumber.png',
    bytes: bytes,
    mimeType: 'image/png',
    windowsOptions: const WindowsOptions(saveExtensions: ['png']),
  );
  return uri != null;
}
