import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';

/// A run's picture folds into the hold of the one before it only where it IS
/// that picture (굽기 노출 기본값 = 중복 접기): one that differs anywhere is a
/// cel of its own, under its own number.
///
/// 🐛One pixel of every four was read, so a picture that differed only
/// between them never came in, with nothing said (검증 2026-12-22).
void main() {
  const side = 8;
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-run-folds');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  /// White, but for the pixels [inked] names, black.
  Future<String> writeInked(String name, List<(int x, int y)> inked) async {
    final pixels = Uint8List(side * side * 4)
      ..fillRange(0, side * side * 4, 0xFF);
    for (final (x, y) in inked) {
      pixels.fillRange((y * side + x) * 4, (y * side + x) * 4 + 3, 0);
    }
    final read = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      side,
      side,
      ui.PixelFormat.rgba8888,
      read.complete,
    );
    final image = await read.future;
    try {
      return await writeImagePng(tempDir, name, image);
    } finally {
      image.dispose();
    }
  }

  /// The row the run of [write]'s pictures lands, numbered from 1.
  Future<Layer> runOf(
    WidgetTester tester,
    Future<List<String>> Function() write,
  ) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final before = {for (final layer in s.requireActiveCut.layers) layer.id};
    final landed = await tester.runAsync(() async {
      final paths = await write();
      return s.importDoors.importPictureRun(
        files: [
          for (final (index, path) in paths.indexed)
            (path: path, label: '${index + 1}'),
        ],
        name: 'A',
        settings: const ImportFileSettings(),
      );
    });
    expect(landed, isTrue);
    return s.requireActiveCut.layers
        .where((layer) => !before.contains(layer.id))
        .single;
  }

  List<String?> numbersOf(Layer row) => [
    for (final frame in row.frames) frame.name,
  ];

  testWidgets('🚨a picture one pixel off the one before it is a cel of its '
      'own, wherever the pixel is', (tester) async {
    // Every place a pixel can be in its word of four, and both halves of the
    // word two of them are read as.
    for (var x = 0; x < side; x += 1) {
      final row = await runOf(
        tester,
        () async => [
          await writeInked('A1.png', const []),
          await writeInked('A2.png', [(x, 3)]),
          await writeInked('A3.png', [(x, 3), (x, 5)]),
        ],
      );
      expect(numbersOf(row), ['1', '2', '3'], reason: 'column $x');
    }
  });

  testWidgets('🚨a picture that differs in one channel alone is a cel of its '
      'own', (tester) async {
    for (final (channel, reds) in [
      ('red', [0x05000000, 0x07000000, 0x06000000, 0x04000000]),
      ('green', [0x00050000, 0x00070000, 0x00060000, 0x00040000]),
      ('blue', [0x00000500, 0x00000700, 0x00000600, 0x00000400]),
    ]) {
      final row = await runOf(
        tester,
        () async => [
          for (final (index, colour) in reds.indexed)
            await writeSolidPng(
              tempDir,
              'B${index + 1}.png',
              rgba: colour | 0xFF,
            ),
        ],
      );
      expect(numbersOf(row), ['1', '2', '3', '4'], reason: channel);
    }
  });

  testWidgets('the same picture again is held', (tester) async {
    final row = await runOf(
      tester,
      () async => [
        await writeInked('C1.png', const [(1, 1)]),
        await writeInked('C2.png', const [(1, 1)]),
        await writeInked('C3.png', const [(2, 1)]),
      ],
    );
    expect(numbersOf(row), ['1', '3']);
    expect(
      {
        for (final entry in row.timeline.entries)
          entry.key: entry.value.length,
      },
      {0: 2, 2: 1},
    );
  });
}
