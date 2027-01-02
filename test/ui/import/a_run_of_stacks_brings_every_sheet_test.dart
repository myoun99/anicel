import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';

import '../../helpers/import_warnings.dart';
import '../../helpers/psd_fixture.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';

/// 🗣️F-690 (유저 2026-12-10): 「묶어진 psd파일 … 4장정도 임포트시 … 다른장
/// 아예 임포트 안되는게 맞는듯」. A numbered run of Photoshop files to EXPAND
/// — a PSD's option by default — brings every sheet its span keeps, each
/// expanded as one picked alone is (🗣️F-690-Q1 = 3 「장마다 따로 펼친다」).
/// ↩️Only the picked sheet came in; the others went missing without a
/// word. A sheet late from the cloud:
/// `a_sheet_late_from_the_cloud_is_waited_for_test`.
///
/// 🚨AND THE ROW IS ASKED, as a sheet alone is (검증/서피스 2026-12-27, card
/// a-numbered-run-of-psds-is-never-asked-to-merge): merged, its sheets are
/// one layer's frames.
///
/// A sheet that was flattened has no stack, and is the one picture that it
/// is (H72).
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-run-of-stacks');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  Future<String> writeSheet(
    String name, {
    int merged = 0,
    bool flat = false,
  }) async {
    final file = File('${tempDir.path}${Platform.pathSeparator}$name');
    await file.writeAsBytes(
      buildPsd(
        width: 4,
        height: 4,
        layers: [
          if (!flat)
            PsdTestLayer(
              name: 'ink',
              left: 0,
              top: 0,
              right: 4,
              bottom: 4,
              planes: psdSolidPlanes(4, 4, [10, 20, 30]),
            ),
        ],
        compositePlanes: psdSolidPlanes(4, 4, [merged, merged, merged]),
      ),
    );
    return file.path;
  }

  /// The import window on the file that [write] answers.
  Future<(EditorSessionManager, String)> theWindow(
    WidgetTester tester,
    Future<String> Function() write,
  ) async {
    // Wide enough that the table's last columns stand in it.
    tester.view.physicalSize = const Size(2200, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final picked = (await tester.runAsync(write))!;
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportDialog(session: s, initialPaths: [picked]),
        ),
      ),
    );
    return (s, picked);
  }

  /// The import window with S1 of S1–S3 picked, its row the run's — S2
  /// flattened where it is [flatInside].
  Future<(EditorSessionManager, String)> theRun(
    WidgetTester tester, {
    bool flatInside = false,
  }) async {
    final (s, picked) = await theWindow(tester, () async {
      final first = await writeSheet('S1.psd', merged: 40);
      await writeSheet('S2.psd', merged: 80, flat: flatInside);
      await writeSheet('S3.psd', merged: 120);
      return first;
    });
    final name = find.byKey(ValueKey<String>('import-name-$picked'));
    expect(
      await settleAsync(
        tester,
        () =>
            name.evaluate().isNotEmpty &&
            tester.widget<Text>(name).data != 'S1',
        step: const Duration(milliseconds: 50),
      ),
      isTrue,
      reason: '⛔fixture: the row stands as the run it brings',
    );
    return (s, picked);
  }

  /// What the cut stood in holds beyond [before], once [enough] of it does.
  Future<List<Layer>> imported(
    WidgetTester tester,
    EditorSessionManager s, {
    required bool Function(List<Layer> added) enough,
  }) async {
    final before = {for (final layer in s.requireActiveCut.layers) layer.id};
    List<Layer> added() => [
      for (final layer in s.requireActiveCut.layers)
        if (!before.contains(layer.id)) layer,
    ];
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);
    await settleAsync(tester, () => enough(added()));
    await tester.pumpAndSettle();
    return added();
  }

  Finder said(String picked, PsdPlaceMode mode) => find.descendant(
    of: find.byKey(ValueKey<String>('import-cell-option-$picked')),
    matching: find.text(importPsdLabel(mode)),
  );

  testWidgets('S1 picked, S1–S3 each come in as a stack of their own', (
    tester,
  ) async {
    final (s, picked) = await theRun(tester);
    expect(said(picked, PsdPlaceMode.expand), findsOneWidget);

    final stacks = [
      for (final layer in await imported(
        tester,
        s,
        enough: (added) =>
            added.where((layer) => layer.kind == LayerKind.folder).length >= 3,
      ))
        if (layer.kind == LayerKind.folder) layer.name,
    ];

    expect(stacks..sort(), ['S1', 'S2', 'S3']);
  });

  testWidgets('🎯a flattened file comes in as the one picture it is, and '
      'nothing is said of it (H72)', (tester) async {
    final (s, picked) = await theWindow(
      tester,
      () => writeSheet('S.psd', merged: 40, flat: true),
    );
    expect(said(picked, PsdPlaceMode.expand), findsOneWidget);

    final added = await imported(
      tester,
      s,
      enough: (added) => added.isNotEmpty,
    );

    expect([for (final row in added) (row.name, row.kind)], [
      ('S', LayerKind.image),
    ]);
    expect(added.single.mediaReference, isNull, reason: 'its bake was on');
    expect(importWarningsButton, findsNothing);
  });

  testWidgets('a flattened sheet of a run is one picture between the others\' '
      'stacks', (tester) async {
    final (s, _) = await theRun(tester, flatInside: true);

    final added = await imported(
      tester,
      s,
      enough: (added) =>
          added.where((layer) => layer.kind == LayerKind.folder).length >= 2,
    );

    expect([
      for (final row in added)
        if (row.kind == LayerKind.folder) row.name,
    ]..sort(), ['S1', 'S3']);
    final flat = added.singleWhere(
      (row) => row.kind != LayerKind.folder && row.folderId == null,
    );
    expect(
      (flat.name, flat.frames.single.name),
      ('S', '2'),
      reason: 'named as a picture of the run is',
    );
  });

  testWidgets('🚨merged, the run is one layer, a frame a sheet', (
    tester,
  ) async {
    final (s, picked) = await theRun(tester);
    // ⛔No settling: the preview turns its spinner till the picture is read.
    Future<void> press(String key) async {
      await tester.tap(find.byKey(ValueKey<String>(key)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    await press('import-cell-option-$picked');
    await press('import-option-option-${PsdPlaceMode.merge.name}');
    expect(said(picked, PsdPlaceMode.merge), findsOneWidget);

    final added = await imported(
      tester,
      s,
      enough: (added) => added.isNotEmpty,
    );

    expect(added.single.name, 'S');
    expect([for (final frame in added.single.frames) frame.name], [
      '1',
      '2',
      '3',
    ]);
  });
}
