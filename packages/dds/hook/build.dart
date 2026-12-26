import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Компилира DDS и обвивката към приложението.
void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;

    final sources =
        Directory.fromUri(input.packageRoot.resolve('third_party/dds/src/'))
            .listSync()
            .map((f) => f.uri.pathSegments.last)
            .where((name) => name.endsWith('.cpp'))
            .map((name) => 'third_party/dds/src/$name')
            .toList()
          ..sort();

    final windows = input.config.code.targetOS == OS.windows;
    await CBuilder.library(
      name: 'bridge_dds',
      assetName: 'dds.dart',
      language: Language.cpp,
      cppLinkStdLib: input.config.code.targetOS == OS.android
          ? 'c++_static'
          : null,
      sources: ['src/bridge_dds.cpp', ...sources],
      includes: ['third_party/dds/include', 'third_party/dds/src'],
      defines: {
        'DDS_THREADS_STL': null,
        // 4 нишки с малки таблици: ~225 MB вместо ~370 MB при същата скорост.
        'DDS_MAX_THREADS': '4',
        'DDS_MAX_MEMORY_MB': '100',
      },
      // DDS разчита, че char е със знак, а на ARM по подразбиране не е.
      // --no-undefined: липсваща библиотека спира build-а, а не приложението.
      flags: windows
          ? ['/EHsc']
          : ['-fsigned-char', '-fexceptions', '-Wl,--no-undefined'],
      libraries: windows ? [] : ['m'],
    ).run(input: input, output: output);
  });
}
