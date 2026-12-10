import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';

import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';

/// 🗣️I-216-Q1 = 3 (유저 2026-12-10): 「선택한 파일만? 버튼있어서 안묶고 내가
/// 직접 선택해서 넣은거만 존재하게」 — the source line's pill: on, a picked
/// picture comes in without the run its folder holds it in, and pictures
/// picked together that number together still run together.
void main() {
  late Directory tempDir;
  late Map<String, String> at;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-picked-alone');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  Future<void> writeFolder(WidgetTester tester) async {
    at = (await tester.runAsync(() async {
      return {
        for (final (name, rgba) in [
          ('A1', 0x112233FF),
          ('A2', 0x445566FF),
          ('A3', 0x778899FF),
        ])
          name: await writeSolidPng(tempDir, '$name.png', rgba: rgba),
      };
    }))!;
  }

  Finder pill() => find.byKey(const ValueKey<String>('import-only-picked'));

  /// A1's row standing as the whole run its folder holds it in.
  final whole = AppText.strings.imRunSpan('A1', 'A3', 3);

  /// The pill's word and whether it is lit.
  (String, bool) said(WidgetTester tester) {
    final shown = tester.widget<Pill>(pill());
    return (shown.label, shown.selected);
  }

  /// The import window over [picked], taking more through [inbox].
  Future<EditorSessionManager> open(
    WidgetTester tester,
    List<String> picked, {
    ImportWindowInbox? inbox,
  }) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportDialog(session: s, initialPaths: picked, inbox: inbox),
        ),
      ),
    );
    return s;
  }

  Future<void> standsAs(
    WidgetTester tester,
    String path,
    String standing,
  ) async {
    final name = find.byKey(ValueKey<String>('import-name-$path'));
    final reading = find.byKey(ValueKey<String>('import-reading-$path'));
    expect(
      await settleAsync(
        tester,
        () =>
            name.evaluate().isNotEmpty &&
            tester.widget<Text>(name).data == standing &&
            reading.evaluate().isEmpty,
        step: const Duration(milliseconds: 50),
      ),
      isTrue,
      reason: name.evaluate().isEmpty
          ? 'no row for $path'
          : 'stands as ${tester.widget<Text>(name).data}, not $standing',
    );
  }

  Future<List<Layer>> place(
    WidgetTester tester,
    EditorSessionManager s,
  ) async {
    final before = {for (final layer in s.requireActiveCut.layers) layer.id};
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);
    await tester.pumpAndSettle();
    return [
      for (final layer in s.requireActiveCut.layers)
        if (!before.contains(layer.id)) layer,
    ];
  }

  testWidgets('the pill stands in its place from the first, off — and on, '
      'a picture picked alone comes in alone', (tester) async {
    await writeFolder(tester);
    final s = await open(tester, [at['A1']!]);
    await standsAs(tester, at['A1']!, whole);
    expect(said(tester), (AppText.strings.imWithTheirRuns, false));

    await tester.tap(pill());
    await standsAs(tester, at['A1']!, 'A1');
    expect(said(tester), (AppText.strings.imOnlyPicked, true));

    final added = await place(tester, s);
    expect(added, hasLength(1));
    expect(added.single.name, 'A1');
    expect(added.single.frames, hasLength(1));
  });

  testWidgets('pictures picked together that number together run together, '
      'and none their folder holds beside them', (tester) async {
    await writeFolder(tester);
    final s = await open(tester, [at['A1']!, at['A3']!]);
    await tester.tap(pill());
    await standsAs(
      tester,
      at['A1']!,
      AppText.strings.imRunSpan('A1', 'A3', 2),
    );

    final added = await place(tester, s);
    expect(added, hasLength(1));
    expect([for (final frame in added.single.frames) frame.name], ['1', '3']);
  });

  testWidgets('off again, the run comes back whole', (tester) async {
    await writeFolder(tester);
    await open(tester, [at['A1']!]);
    await standsAs(tester, at['A1']!, whole);

    await tester.tap(pill());
    await standsAs(tester, at['A1']!, 'A1');
    await tester.tap(pill());
    await standsAs(tester, at['A1']!, whole);
  });

  testWidgets('a picture added while the pill is on, its run is measured '
      'once it is off', (tester) async {
    await writeFolder(tester);
    final b = (await tester.runAsync(() async {
      final folder = await Directory(
        '${tempDir.path}${Platform.pathSeparator}b',
      ).create();
      return [
        for (final name in ['B1', 'B2', 'B3'])
          await writeSolidPng(folder, '$name.png', rgba: 0x223344FF),
      ];
    }))!;
    final inbox = ImportWindowInbox();
    await open(tester, [at['A1']!], inbox: inbox);
    await standsAs(tester, at['A1']!, whole);
    await tester.tap(pill());
    await standsAs(tester, at['A1']!, 'A1');

    // Handed in while alone: B2 and B3 were never asked their sizes.
    unawaited(
      inbox.takeIn([
        FolderGrant(
          status: FolderPickStatus.granted,
          path: b.first,
          kind: GrantKind.file,
        ),
      ]),
    );
    await standsAs(tester, b.first, 'B1');
    await tester.tap(pill());
    await standsAs(tester, b.first, AppText.strings.imRunSpan('B1', 'B3', 3));
  });
}
