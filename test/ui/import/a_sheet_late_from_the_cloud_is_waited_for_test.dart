import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/cloud_placeholder.dart';
import '../../helpers/psd_fixture.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';

/// A numbered run brings pictures the person did not pick, and any of them
/// can be a cloud file whose bytes come late. Both doors that bring a run
/// wait for each one as for the one picked — the run of pictures that
/// lands as one layer's frames (I-76), and the run of Photoshop files that
/// lands as a stack each (🗣️F-690-Q1 = 3, 유저 2026-12-10 「장마다 따로
/// 펼친다」).
///
/// ⚠️Each sheet turns into a placeholder (an empty file) only once its row
/// stands as the run: a size not read cuts the run there.
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-late-sheet');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  final cloudLine = AppText.strings.openWaitingCloudTemplate
      .split('{sec}')
      .first;

  /// Opens the window on [picked] and waits till its row stands as the run
  /// it brings.
  Future<EditorSessionManager> open(
    WidgetTester tester,
    String picked,
  ) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportDialog(session: s, initialPaths: [picked]),
        ),
      ),
    );
    final name = find.byKey(ValueKey<String>('import-name-$picked'));
    final reading = find.byKey(ValueKey<String>('import-reading-$picked'));
    final first = File(picked).uri.pathSegments.last.split('.').first;
    expect(
      await settleAsync(
        tester,
        () =>
            name.evaluate().isNotEmpty &&
            tester.widget<Text>(name).data != first &&
            reading.evaluate().isEmpty,
        step: const Duration(milliseconds: 50),
      ),
      isTrue,
      reason: '⛔fixture: the row stands as the run it brings, measured',
    );
    return s;
  }

  /// Turns [late] into a placeholder, imports, and gives its [bytes] back
  /// only once the run is seen waiting for it.
  Future<void> importWithALateSheet(
    WidgetTester tester,
    String late,
    Uint8List bytes,
  ) async {
    await tester.runAsync(() => emptyWhenFree(File(late)));
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    final waiting = find.descendant(
      of: find.byKey(const ValueKey<String>('import-progress-dialog')),
      matching: find.textContaining(cloudLine),
    );
    expect(
      await settleAsync(
        tester,
        () => waiting.evaluate().isNotEmpty,
        step: const Duration(milliseconds: 300),
      ),
      isTrue,
      reason: 'the late sheet is waited for',
    );
    await tester.runAsync(() => File(late).writeAsBytes(bytes));
    await pumpPastTheWaitWindow(tester);
    await tester.pumpAndSettle();
  }

  testWidgets('a stack late from the cloud comes in as a stack of its own',
      (tester) async {
    Uint8List sheet(int shade) => buildPsd(
      width: 4,
      height: 4,
      layers: [
        PsdTestLayer(
          name: 'ink',
          left: 0,
          top: 0,
          right: 4,
          bottom: 4,
          planes: psdSolidPlanes(4, 4, [shade, 20, 30]),
        ),
      ],
      compositePlanes: [Uint8List(16), Uint8List(16), Uint8List(16)],
    );
    final paths = (await tester.runAsync(() async {
      return [
        for (final (index, name) in ['S1.psd', 'S2.psd', 'S3.psd'].indexed)
          (await File(
            '${tempDir.path}${Platform.pathSeparator}$name',
          ).writeAsBytes(sheet(10 + index))).path,
      ];
    }))!;
    final s = await open(tester, paths.first);
    final before = {for (final layer in s.requireActiveCut.layers) layer.id};

    await importWithALateSheet(tester, paths[1], sheet(11));

    expect(
      [
        for (final layer in s.requireActiveCut.layers)
          if (!before.contains(layer.id) && layer.kind == LayerKind.folder)
            layer.name,
      ]..sort(),
      ['S1', 'S2', 'S3'],
    );
  });

  testWidgets('a picture late from the cloud comes in as its frame', (
    tester,
  ) async {
    final paths = (await tester.runAsync(() async {
      return [
        await writeSolidPng(tempDir, 'A1.png', rgba: 0x112233FF),
        await writeSolidPng(tempDir, 'A2.png', rgba: 0x445566FF),
        await writeSolidPng(tempDir, 'A3.png', rgba: 0x778899FF),
      ];
    }))!;
    final late = (await tester.runAsync(() => File(paths[1]).readAsBytes()))!;
    final s = await open(tester, paths.first);
    final before = {for (final layer in s.requireActiveCut.layers) layer.id};

    await importWithALateSheet(tester, paths[1], late);

    final added = <Layer>[
      for (final layer in s.requireActiveCut.layers)
        if (!before.contains(layer.id)) layer,
    ];
    expect(added, hasLength(1));
    expect([for (final frame in added.single.frames) frame.name], [
      '1',
      '2',
      '3',
    ]);
  });
}
