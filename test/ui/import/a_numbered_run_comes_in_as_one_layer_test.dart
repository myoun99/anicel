// A PICTURE'S NUMBERED RUN COMES IN AS ONE LAYER (I-76).
//
// 🗣️유저 2026-10-06: 「A1 임포트하면 A2,A3같은 파일들 인식해서 다 새 레이어가
// 아니라 새 레이어의 새 프레임으로서? 동영상이나 뭐 그런거에서 쓰는거 법
// 통일」 · I-76-Q1 (10-08): 「창의 그 파일 줄에서 고른다(기본: 함께)」 —
// 「A1-A3 이렇게 한 레이어의 세 프레임으로 인식하는 느낌」.
//
// F-392 (10-17): 「그냥 A면 이라는거 없이 숫자면 연속되도록」 · 「중간에
// 해상도 다른거만나면 항목으로서 독립시키도록」 — a run is the pictures named
// the same but for their last number (`PictureRunsAmong`), as far as they hold
// one size, and it lands the way an animated picture does: one layer, a
// picture the one before it showed folding into that one's exposure.
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/services/media/media_facts.dart';
import 'package:anicel/src/services/persistence/provider_documents.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/byte_size_label.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show layerKindDisplayName;
import 'package:anicel/src/ui/widgets/app_tooltip.dart';
import 'package:anicel/src/ui/widgets/boolean_dot.dart';
import 'package:anicel/src/ui/widgets/transport_bar.dart';

import '../../helpers/import_warnings.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';
import '../../helpers/import_rows.dart';
import '../../helpers/import_span.dart';
import '../../helpers/text_finders.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-numbered-run');
  });

  tearDown(() => deleteTempQuietly(tempDir));
  tearDown(SummonedTooltip.dismiss);

  /// `A1` and `A2` the same picture, `A3` another, and `B1` alone.
  Future<Map<String, String>> writeFolder(WidgetTester tester) async =>
      (await tester.runAsync(() async {
        return {
          'A1': await writeSolidPng(tempDir, 'A1.png', rgba: 0x112233FF),
          'A2': await writeSolidPng(tempDir, 'A2.png', rgba: 0x112233FF),
          'A3': await writeSolidPng(tempDir, 'A3.png', rgba: 0x445566FF),
          'B1': await writeSolidPng(tempDir, 'B1.png', rgba: 0x778899FF),
        };
      }))!;

  /// What a cell reads — a button's word, or the dash of a question that
  /// does not apply.
  String cellText(WidgetTester tester, String column, String path) {
    final cell = find.byKey(ValueKey<String>('import-cell-$column-$path'));
    final widget = tester.widget(cell);
    if (widget is Text) {
      return widget.data!;
    }
    return tester
        .widget<Text>(find.descendant(of: cell, matching: find.anyText()))
        .data!;
  }

  /// What a row's name reads — a run's row's is the span it brings (🗣️H95).
  String nameOf(WidgetTester tester, String path) => tester
      .widget<Text>(find.byKey(ValueKey<String>('import-name-$path')))
      .data!;

  /// A standing row's [name] as [rowsStanding] says it.
  String standingName(Text name) {
    final path = (name.key! as ValueKey<String>).value.substring(
      'import-name-'.length,
    );
    final reading = find
        .byKey(ValueKey<String>('import-reading-$path'))
        .evaluate()
        .isNotEmpty;
    return reading ? '${name.data!} (reading)' : name.data!;
  }

  /// Every row the window stands, by name, in its order — each still being
  /// read marked so (F-678: its resolution cell turns the spinner) — and
  /// whether Import can be pressed.
  String rowsStanding(WidgetTester tester) {
    final names = [
      for (final element in find
          .byWidgetPredicate(
            (widget) => switch (widget.key) {
              ValueKey<String>(:final value) => value.startsWith(
                'import-name-',
              ),
              _ => false,
            },
          )
          .evaluate())
        standingName(element.widget as Text),
    ];
    final live = tester
        .widget<ButtonStyleButton>(
          find.byKey(const ValueKey<String>('import-run-button')),
        )
        .enabled;
    return '$names ${live ? 'import on' : 'import off'}';
  }

  /// The window on [paths], once the pictures each of [runs] runs with are
  /// measured — every picked path, unless the test names fewer: a run is
  /// known when its sizes are (F-392), and then its row stops reading
  /// (F-678), its name saying its span or, left alone, its option cell asking
  /// the kind of one picture. Each frame on the way, from the first, what it
  /// stood is put on [stood] when it changed ([rowsStanding]). The window is
  /// [width] wide: past
  /// what its two zones ask together, the list is laid out as wide as it
  /// asks to be rather than as wide as the window lets it.
  Future<EditorSessionManager> open(
    WidgetTester tester,
    List<String> paths, {
    List<String>? runs,
    double width = 1400,
    List<String>? stood,
  }) async {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    void watch() {
      final now = rowsStanding(tester);
      if (stood != null && (stood.isEmpty || stood.last != now)) {
        stood.add(now);
      }
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportDialog(session: s, initialPaths: paths),
        ),
      ),
    );
    watch();
    await tester.pump();
    watch();
    expect(
      await settleAsync(
        tester,
        () => (runs ?? paths).every(
          (path) =>
              find
                  .byKey(ValueKey<String>('import-name-$path'))
                  .evaluate()
                  .isNotEmpty &&
              find
                  .byKey(ValueKey<String>('import-reading-$path'))
                  .evaluate()
                  .isEmpty &&
              (nameOf(tester, path) != mediaFileNameParts(path).name ||
                  cellText(tester, 'option', path) != '—'),
        ),
        step: const Duration(milliseconds: 50),
        everyFrame: watch,
      ),
      isTrue,
      reason: '⛔fixture: each run is measured',
    );
    watch();
    return s;
  }

  /// Places what the window holds, and answers the layers that brought —
  /// by id: the default project has an `A` of its own.
  Future<List<Layer>> place(WidgetTester tester, EditorSessionManager s) async {
    final before = {for (final layer in s.requireActiveCut.layers) layer.id};
    List<Layer> added() => [
      for (final layer in s.requireActiveCut.layers)
        if (!before.contains(layer.id)) layer,
    ];
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);
    await settleAsync(tester, () => added().isNotEmpty);
    await tester.pumpAndSettle();
    return added();
  }

  // 🗣️H95 (유저 2026-11-26): 「이름엔 B3이렇게 되있는데 옵션에 B1-B5 이렇게
  // 되있으니 알기힘듬. 이 묶인걸 옵션행에 두는게아니라 그냥 이름행에서
  // 대체되도록」.
  testWidgets('the row is named by the run it would bring — its option cell '
      'says nothing of it — and a picture alone in its symbol is asked the '
      'kind of one picture', (tester) async {
    final files = await writeFolder(tester);
    await open(
      tester,
      [files['A1']!, files['B1']!],
      runs: [files['A1']!],
    );

    expect(
      nameOf(tester, files['A1']!),
      AppText.strings.imRunSpan('A1', 'A3', 3),
    );
    expect(cellText(tester, 'option', files['A1']!), '—');
    expect(
      cellText(tester, 'option', files['B1']!),
      layerKindDisplayName(LayerKind.bornOfOnePicture),
      reason: 'a picture alone in its symbol is one picture, asked the kind '
          'of layer it comes in as (asset-placement-presets Q4)',
    );
  });

  testWidgets('numbers alone run too: `1` · `2` come in as one layer named by '
      'their folder, its frames by their numbers (F-392)', (tester) async {
    final files = (await tester.runAsync(() async {
      final folder = await Directory(
        '${tempDir.path}${Platform.pathSeparator}walk',
      ).create();
      return [
        await writeSolidPng(folder, '1.png', rgba: 0x112233FF),
        await writeSolidPng(folder, '2.png', rgba: 0x445566FF),
      ];
    }))!;
    final s = await open(tester, [files.first]);
    expect(
      nameOf(tester, files.first),
      AppText.strings.imRunSpan('1', '2', 2),
    );

    final added = await place(tester, s);

    expect(added, hasLength(1));
    expect(added.single.name, 'walk');
    expect([for (final frame in added.single.frames) frame.name], ['1', '2']);
  });

  // 🗣️(판단 = 관제 2026-12-22): 6 and 6a to 6i on a studio's column, of which
  // 6e came in as a row of its own, 6's 연출 correction (검증/서피스).
  for (final (where, side, cels) in [
    ('in the run', 4, ['6c', '6d', '6e']),
    ('and where another size keeps it alone', 8, ['6e']),
  ]) {
    testWidgets('🎯a corrector\'s letter that comes next of its number is a '
        'cel\'s — $where', (tester) async {
      final files = (await tester.runAsync(
        () async => [
          for (final (index, name) in ['C6c', 'C6d', 'C6e'].indexed)
            await writeSolidPng(
              tempDir,
              '$name.png',
              rgba: (0x10 + index) << 24 | 0x2233FF,
              width: name == 'C6e' ? side : 4,
              height: name == 'C6e' ? side : 4,
            ),
        ],
      ))!;
      final s = await open(tester, [files.last]);
      final landed = (await place(tester, s)).single;
      expect(landed.name, 'C');
      expect(landed.mark.revise, isNull);
      expect([for (final frame in landed.frames) frame.name], cels);
    });
  }

  testWidgets('🚨a picture of another size stops the run: each side of it '
      'comes in as its own layer, and it alone (F-392: 「중간에 해상도 '
      '다른거만나면 항목으로서 독립시키도록」)', (tester) async {
    final files = (await tester.runAsync(() async {
      return {
        for (final (index, name) in ['A1', 'A2', 'A3', 'A4', 'A5'].indexed)
          name: await writeSolidPng(
            tempDir,
            '$name.png',
            width: name == 'A3' ? 16 : 8,
            rgba: 0x10203000 + index * 0x10 + 0xF,
          ),
      };
    }))!;
    final s = await open(
      tester,
      [files['A1']!, files['A3']!, files['A5']!],
      runs: [files['A1']!, files['A5']!],
    );
    expect(
      nameOf(tester, files['A1']!),
      AppText.strings.imRunSpan('A1', 'A2', 2),
    );
    expect(
      nameOf(tester, files['A5']!),
      AppText.strings.imRunSpan('A4', 'A5', 2),
    );
    expect(
      cellText(tester, 'option', files['A3']!),
      layerKindDisplayName(LayerKind.bornOfOnePicture),
      reason: 'cut off by its size, it is one picture — asked its kind',
    );

    final added = await place(tester, s);

    expect(
      [for (final layer in added) (layer.name, layer.frames.length)],
      unorderedEquals([('A', 2), ('A', 2), ('A', 1)]),
    );
    expect(
      [
        for (final layer in added) [for (final frame in layer.frames) frame.name],
      ],
      unorderedEquals([
        ['1', '2'],
        ['3'],
        ['4', '5'],
      ]),
    );
  });

  // ↩️「a run's word is never cut — its column is as wide as the widest word
  // a row says」 (I-76). 🗣️F-582, 유저 2026-11-10: 「옵션행이 길이에 따라
  // 커져서 임포트창이 커지는데, 해당 옵션행은 고정길이로 둬서 길어지면 …
  // 생략. 풀네임은 호버해서 툴팁으로 알도록」 — the table keeps one room
  // whatever the files are named; since H95 the span is the row's name,
  // cut where the name's room ends.
  testWidgets('🚨a run of long names widens nothing: its span is cut where '
      'the name\'s room ends and says its whole on a hover, and a span the '
      'room holds is whole (F-582 · H95)', (tester) async {
    const long = 'background_street_night_take';
    final (short, wide) = (await tester.runAsync(() async {
      await writeSolidPng(tempDir, 'A2.png');
      await writeSolidPng(tempDir, '${long}0002.png');
      return (
        await writeSolidPng(tempDir, 'A1.png'),
        await writeSolidPng(tempDir, '${long}0001.png'),
      );
    }))!;
    RenderParagraph spanOf(String path) => tester.renderObject(
      find.descendant(
        of: find.byKey(ValueKey<String>('import-name-$path')),
        matching: find.anyRichText(),
      ),
    );
    final list = find.byType(ImportFileTable);
    double listWidth() => tester.getSize(list).width;
    // What the list asks to be, of the rows and columns it was given.
    double asked() {
      final table = tester.widget<ImportFileTable>(list);
      return ImportTableMetrics.of(
        tester.element(list),
        rows: table.rows,
        columns: table.columns,
      ).preferredWidth;
    }

    // A window with room for what the list asks: in a narrower one the
    // list is as wide as the window lets it, whatever its rows say.
    const roomy = 3000.0;
    await open(tester, [short], width: roomy);
    expect(nameOf(tester, short), AppText.strings.imRunSpan('A1', 'A2', 2));
    expect(listWidth(), asked(), reason: '⛔전제: as wide as it asks to be');
    expect(spanOf(short).didExceedMaxLines, isFalse, reason: 'it fits');
    final width = listWidth();

    await tester.pumpWidget(const SizedBox());
    await open(tester, [short, wide], width: roomy);
    final whole = AppText.strings.imRunSpan('${long}0001', '${long}0002', 2);
    expect(nameOf(tester, wide), whole);
    expect(listWidth(), asked(), reason: '⛔전제: as wide as it asks to be');
    expect(listWidth(), width, reason: 'the list is no wider for the run');
    expect(spanOf(short).didExceedMaxLines, isFalse);
    expect(spanOf(wide).didExceedMaxLines, isTrue, reason: 'cut at the room');

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await tester.pump();
    await mouse.moveTo(
      tester.getCenter(
        find.byKey(ValueKey<String>('import-name-$wide')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(SummonedTooltip.debugShownMessage, whole);
  });

  testWidgets('🚨together, the run is ONE layer named by its symbol, its '
      'frames by their numbers — the same picture twice is one cel held '
      'twice, and baked, no file of it is in the pool', (tester) async {
    final files = await writeFolder(tester);
    final s = await open(tester, [files['A1']!]);

    final added = await place(tester, s);

    expect(added, hasLength(1), reason: 'one layer for the whole run');
    final run = added.single;
    expect(run.name, 'A');
    expect([for (final frame in run.frames) frame.name], ['1', '3']);
    expect(
      {
        for (final entry in run.timeline.entries)
          entry.key: entry.value.length,
      },
      {0: 2, 2: 1},
      reason: 'A2 is A1 again: held, not drawn twice',
    );
    final project = s.repository.requireProject();
    for (final name in ['A1', 'A2', 'A3']) {
      expect(
        project.mediaAssetByPath(normalizedMediaPath(files[name]!)),
        isNull,
        reason: '$name is baked into the run — a baked placement registers '
            'nothing (F-282-Q6; ↩️each registered on its own)',
      );
    }
  });

  testWidgets('🗣️F-679: the bar rises as each picture of the run is read — '
      'waited for, then read for the fold — before a cel is rasterized '
      '(「처음 임포트하는중의 0%가 김」)', (tester) async {
    final files = await writeFolder(tester);
    final s = await open(tester, [files['A1']!]);

    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    final lines = watchTheLine(tester);
    final whileReading = <double>[];
    watchTheBar(
      tester,
      onShare: (share) {
        if (lines.isNotEmpty && lines.last == AppText.strings.imStepReading) {
          whileReading.add(share);
        }
      },
    );
    await pumpPastTheWaitWindow(tester);

    expect(
      s.requireActiveCut.layers.where((layer) => layer.name == 'A'),
      hasLength(2),
      reason: 'CONTROL: the run came in beside the project\'s own A',
    );
    expect(
      whileReading.toSet(),
      hasLength(greaterThanOrEqualTo(6)),
      reason: 'three pictures waited for and three read for the fold, each '
          'counted as it is: $whileReading',
    );
    expect(
      lines.indexOf(AppText.strings.imStepReading),
      lessThan(lines.indexOf(AppText.strings.imStepRasterizing)),
      reason: '$lines',
    );
  });

  // 🗣️F-282 (유저 2026-10-09, 시안 ③ · ④): 「연번은 들어갈 범위만(A2–A3) —
  // 미리보기의 IN/OUT, 동영상과 같은 법」 · 한 장만 = IN 과 OUT 이 같은 장.
  // ↩️「함께 / 이 파일만」 in the cell.
  int previewPages(WidgetTester tester) =>
      tester.widget<TransportBar>(find.byType(TransportBar)).frameCount;

  String? plate(WidgetTester tester) => tester
      .widget<BrushCanvasPanel>(find.byType(BrushCanvasPanel))
      .documentName;

  testWidgets('the preview pages through the run — its transport counts the '
      'run\'s pictures, and its plate names the one stood on; 🗣️F-617: a '
      'step stands on the picture shown until the next has opened, and goes '
      'with it (「연번이면 재생헤드 이전위치,이전그림」)', (tester) async {
    final files = await writeFolder(tester);
    await open(tester, [files['A1']!]);
    await settleLoadedPages(tester);
    int stoodOn() =>
        tester.widget<TransportBar>(find.byType(TransportBar)).currentFrame;

    expect(previewPages(tester), 3, reason: 'A1 · A2 · A3, a page each');
    expect(plate(tester), 'A1.png');

    await tester.tap(
      find.byKey(const ValueKey<String>('transport-step-forward')),
    );
    await tester.pump();
    expect(plate(tester), 'A1.png', reason: 'A2 has not opened yet');
    expect(stoodOn(), 0);

    expect(
      await settleAsync(tester, () => plate(tester) == 'A2.png'),
      isTrue,
      reason: '시안: 「A2.png · 2 / 3」',
    );
    expect(stoodOn(), 1);
  });

  testWidgets('a picture IN/OUT leave out is named in the ink of what is off, '
      'where the head stays — the export preview\'s law', (tester) async {
    final files = await writeFolder(tester);
    await open(tester, [files['A1']!]);
    await settleLoadedPages(tester);
    bool off() => tester
        .widget<BrushCanvasPanel>(find.byType(BrushCanvasPanel))
        .documentAbsent;
    expect(off(), isFalse, reason: '⛔전제: the whole run comes in');

    await keepImportSpan(tester, 2, 3);
    await tester.pump();

    expect(plate(tester), 'A1.png', reason: 'IN/OUT walk no head');
    expect(off(), isTrue, reason: 'A1 does not come in');

    await tester.tap(
      find.byKey(const ValueKey<String>('transport-step-forward')),
    );
    expect(
      await settleAsync(tester, () => plate(tester) == 'A2.png'),
      isTrue,
    );
    expect(off(), isFalse, reason: 'A2 comes in');

    await keepImportSpan(tester, 1, 2);
    await tester.pump();
    expect(plate(tester), 'A2.png', reason: 'IN/OUT walk no head');
    expect(off(), isFalse, reason: 'A2 still comes in');
    await tester.tap(
      find.byKey(const ValueKey<String>('transport-step-forward')),
    );
    expect(
      await settleAsync(tester, () => plate(tester) == 'A3.png'),
      isTrue,
    );
    expect(off(), isTrue, reason: 'OUT lowered past A3: it does not come in');
  });

  testWidgets('a row that only registers is no run: the preview shows its '
      'own file', (tester) async {
    final files = await writeFolder(tester);
    await open(tester, [files['A1']!]);
    final into = find.byKey(
      ValueKey<String>('import-cell-into-${files['A1']}'),
    );
    await tester.ensureVisible(into);
    await settleLoadedPages(tester);
    expect(previewPages(tester), 3, reason: '⛔전제: placed, it is its run');

    await tester.tap(into);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('import-option-into-pool')),
    );
    await settleLoadedPages(tester);

    expect(previewPages(tester), 1, reason: 'registering brings the file in '
        'as it is');
    expect(cellText(tester, 'option', files['A1']!), '—');
  });

  testWidgets('IN and OUT keep a span of the run: A2–A3 come in as one '
      'layer of those two', (tester) async {
    final files = await writeFolder(tester);
    final s = await open(tester, [files['A1']!]);
    await keepImportSpan(tester, 2, 3);

    expect(
      nameOf(tester, files['A1']!),
      AppText.strings.imRunSpan('A2', 'A3', 2),
    );
    final added = await place(tester, s);

    expect(added, hasLength(1));
    expect(added.single.name, 'A');
    expect([for (final frame in added.single.frames) frame.name], ['2', '3']);
  });

  testWidgets('OUT walked back to the run\'s last picture keeps to its end',
      (tester) async {
    final files = await writeFolder(tester);
    await open(tester, [files['A1']!]);
    await keepImportSpan(tester, 2, 2);
    expect(nameOf(tester, files['A1']!), 'A2');

    await keepImportSpan(tester, 2, 3);

    expect(
      nameOf(tester, files['A1']!),
      AppText.strings.imRunSpan('A2', 'A3', 2),
    );
  });

  testWidgets('IN and OUT on ONE picture: that picture comes in alone, as a '
      'picture always did — whichever one they stood on', (tester) async {
    final files = await writeFolder(tester);
    final s = await open(tester, [files['A1']!]);
    await keepImportSpan(tester, 2, 2);
    await rasterizeNone(tester);

    expect(nameOf(tester, files['A1']!), 'A2');
    expect(
      cellText(tester, 'bake', files['A1']!),
      AppText.strings.commonOff,
      reason: 'one picture answers its own bake',
    );
    final added = await place(tester, s);

    expect(added, hasLength(1));
    // Named as the run would name it. ↩️「A2」, its file's whole name, until
    // 유저 2026-12-20 (`pictureNamesOf`).
    expect(added.single.name, 'A');
    expect([for (final frame in added.single.frames) frame.name], ['2']);
    final project = s.repository.requireProject();
    expect(
      project.mediaAssetByPath(normalizedMediaPath(files['A2']!)),
      isNotNull,
      reason: 'drawn from its file, it is kept — as any picture placed',
    );
    expect(
      project.mediaAssetByPath(normalizedMediaPath(files['A1']!)),
      isNull,
      reason: 'nothing of the run but that picture came in',
    );
  });

  testWidgets('🗣️F-679: one picture a span keeps is read in the second half '
      'of the run\'s reading, after the pictures waited for — the bar never '
      'runs back', (tester) async {
    final files = await writeFolder(tester);
    await open(tester, [files['A1']!]);
    await keepImportSpan(tester, 2, 2);

    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    final counted = watchTheBar(tester);
    await pumpPastTheWaitWindow(tester);

    expectOneBar(counted, [0, 1]);
  });

  testWidgets('IN and OUT on one picture leave its bake to the row — two or '
      'more always bake', (tester) async {
    final files = await writeFolder(tester);
    await open(tester, [files['A1']!]);
    final bake = find.byKey(
      ValueKey<String>('import-cell-bake-${files['A1']}'),
    );
    bool answerable() => tester
        .widget<BooleanDot>(
          find.descendant(of: bake, matching: find.byType(BooleanDot)),
        )
        .enabled;
    await tester.ensureVisible(bake);
    await settleLoadedPages(tester);
    expect(
      cellText(tester, 'bake', files['A1']!),
      AppText.strings.commonOn,
      reason: '⛔전제: the whole run bakes',
    );
    expect(answerable(), isFalse, reason: 'locked: the run has one answer');
    await keepImportSpan(tester, 2, 2);

    expect(answerable(), isTrue);
    await tester.tap(bake);
    await tester.pumpAndSettle();
    expect(cellText(tester, 'bake', files['A1']!), AppText.strings.commonOff);
    await tester.tap(bake);
    await tester.pumpAndSettle();
    expect(cellText(tester, 'bake', files['A1']!), AppText.strings.commonOn);
  });

  // 🗣️F-637 (유저 2026-12-02: 「사진1장 임포트시 일단 임포트되고 등록되고
  // 연결된거 찾고 다시 그에따라 갱신되는데, 등록되는것 자체가 두번일어남.
  // 그래서 마지막으로 연결된거 찾고 등록되도록. 전플랫폼.」) — measured frame
  // by frame: A1 alone stood, then 「A1–A5」 thirteen frames on.
  group('a row stands once — as its run (F-637 · F-678)', () {
    // 🗣️F-678 (유저 2026-12-09): 「묶음이 아직 들어오기 전이면 그 줄에
    // 로딩창 표시하는게 투명한듯」. ↩️It stood as no row while measured,
    // and Import waited with it — a press now waits for the reads itself.
    testWidgets('🎯one picture of a run opened alone stands at once as the '
        'run its names say, being read — then as the run its sizes say, '
        'never as itself first', (tester) async {
      final files = await writeFolder(tester);
      final stood = <String>[];
      await open(tester, [files['A1']!], stood: stood);

      final run = AppText.strings.imRunSpan('A1', 'A3', 3);
      expect(stood, ['[$run (reading)] import on', '[$run] import on']);
    });

    testWidgets('🎯two of its pictures picked together stand once, as the '
        'run, and bring it once', (tester) async {
      final files = await writeFolder(tester);
      final stood = <String>[];
      final s = await open(
        tester,
        [files['A1']!, files['A3']!],
        runs: [files['A1']!],
        stood: stood,
      );
      final run = AppText.strings.imRunSpan('A1', 'A3', 3);
      expect(stood, ['[$run (reading)] import on', '[$run] import on']);

      final added = await place(tester, s);

      expect(added, hasLength(1), reason: 'the run, once');
      expect([
        for (final frame in added.single.frames) frame.name,
      ], ['1', '3']);
    });

    testWidgets('🚨the pictures it runs with are asked their size alone — '
        'never their whole files, which the row\'s own is read for', (
      tester,
    ) async {
      final files = await writeFolder(tester);
      String name(String path) => path.split(RegExp(r'[\\/]')).last;
      final whole = <String>[];
      final alone = <String>[];
      ImportDialog.readFacts = (kind, path, hold) {
        whole.add(name(path));
        return readMediaFacts(kind, path, hold);
      };
      ImportDialog.readSize = (path, hold) {
        alone.add(name(path));
        return readPictureSize(path, hold);
      };
      addTearDown(() {
        ImportDialog.readFacts = readMediaFacts;
        ImportDialog.readSize = readPictureSize;
      });

      await open(tester, [files['A1']!]);

      expect(
        nameOf(tester, files['A1']!),
        AppText.strings.imRunSpan('A1', 'A3', 3),
      );
      expect(whole, ['A1.png']);
      expect(alone, ['A2.png', 'A3.png']);
    });

    testWidgets('a picture no folder names a run for stands at once — '
        'nothing of it is waited for', (tester) async {
      final files = await writeFolder(tester);
      final stood = <String>[];
      await open(tester, [files['B1']!], stood: stood);

      expect(stood, ['[B1] import on']);
    });

    testWidgets('a press while the row is read waits for its pictures and '
        'brings the run', (tester) async {
      final files = await writeFolder(tester);
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImportDialog(session: s, initialPaths: [files['A1']!]),
          ),
        ),
      );
      await tester.pump();
      expect(
        rowsStanding(tester),
        '[${AppText.strings.imRunSpan('A1', 'A3', 3)} (reading)] import on',
        reason: 'CONTROL: pressed while the row is read',
      );

      final added = await place(tester, s);

      expect(added, hasLength(1), reason: 'the run, once');
      expect([
        for (final frame in added.single.frames) frame.name,
      ], ['1', '3']);
    });
  });

  // 🗣️F-678 (유저 2026-12-09): 「임포트시의 묶음파일, 라벨쪽 기본값 LO 소재로
  // 두고, 크기는 지금 여러장 묶여도 한 장 크기만 보이는데 묶음시엔 전체
  // 크기로 하도록」.
  group('a run\'s row is a bundle (F-678)', () {
    testWidgets('🎯it comes in LO 소재 where its names say no label — as a '
        'new animation row is born', (tester) async {
      final files = await writeFolder(tester);
      final s = await open(tester, [files['A1']!]);

      final added = await place(tester, s);

      expect(added.single.mark, LayerMark.bornOfKind(LayerKind.animation));
      expect(
        LayerMark.bornOfKind(LayerKind.animation),
        const LayerMark(process: LayerProcess.layout),
      );
    });

    testWidgets('🎯its size is the bytes of the pictures it brings, together '
        '— the span its name says, not one picture\'s', (tester) async {
      final files = await writeFolder(tester);
      // Each picture made a couple of kilobytes long, past its picture:
      // eight pixels of one colour say their size in a few bytes.
      await tester.runAsync(() async {
        for (final name in ['A1', 'A2', 'A3']) {
          await File(
            files[name]!,
          ).writeAsBytes(List.filled(1500, 0), mode: FileMode.append);
        }
      });
      int bytes(List<String> names) => names.fold(
        0,
        (sum, name) => sum + File(files[name]!).lengthSync(),
      );
      await open(tester, [files['A1']!]);

      expect(find.text(byteSizeLabel(bytes(['A1', 'A2', 'A3']))), findsOne);
      expect(
        find.text(byteSizeLabel(bytes(['A1']))),
        findsNothing,
        reason: 'CONTROL: one picture says another size',
      );

      await keepImportSpan(tester, 2, 3);
      expect(find.text(byteSizeLabel(bytes(['A2', 'A3']))), findsOne);
    });
  });

  // 🗣️F-595 ① (유저 2026-11-15: 「A1부터 A8까지 … 8개 선택해서 드롭해서
  // 스샷과 같은 동일한것이 생기는 상황이 발생. 그러니 이 경우 하나로
  // 합쳐지도록. 여러개 중복으로 안생기고」).
  testWidgets('🚨pictures of one run handed in together stand as ONE row — '
      'the run\'s, as its first handed in alone does — and bring it once '
      '(F-595 ①)', (tester) async {
    final files = await writeFolder(tester);
    final s = await open(
      tester,
      [files['A1']!, files['A2']!, files['A3']!],
      runs: [files['A1']!],
    );

    expect(
      nameOf(tester, files['A1']!),
      AppText.strings.imRunSpan('A1', 'A3', 3),
    );
    for (final brought in ['A2', 'A3']) {
      expect(
        find.byKey(ValueKey<String>('import-cell-option-${files[brought]}')),
        findsNothing,
        reason: '$brought is A1\'s row\'s — no row of its own',
      );
    }

    final added = await place(tester, s);

    expect(added, hasLength(1));
    expect(added.single.frames, hasLength(2));
  });

  // 🗣️two-picks-of-one-numbered-run-import-as-one-row (H90, 유저
  // 2026-11-26): 「a2랑 a3 동시임포트해도 a1-a5 이런식으로 하나로 묶이게?」 —
  // two pictures picked from the middle of a run their folder holds whole
  // are one row, the run's, and bring it once.
  testWidgets('🚨two pictures picked from the middle of a run stand as ONE '
      'row — the whole run\'s, A1–A5 — and bring it once (H90)', (
    tester,
  ) async {
    final files = (await tester.runAsync(() async {
      return {
        for (final (index, name) in ['A1', 'A2', 'A3', 'A4', 'A5'].indexed)
          name: await writeSolidPng(
            tempDir,
            '$name.png',
            rgba: 0x10203000 + index * 0x10 + 0xF,
          ),
      };
    }))!;
    final s = await open(
      tester,
      [files['A2']!, files['A3']!],
      runs: [files['A2']!],
    );

    expect(
      nameOf(tester, files['A2']!),
      AppText.strings.imRunSpan('A1', 'A5', 5),
    );
    expect(
      find.byKey(ValueKey<String>('import-cell-option-${files['A3']}')),
      findsNothing,
      reason: 'A3 is A2\'s row\'s — no row of its own',
    );

    final added = await place(tester, s);

    expect(added, hasLength(1));
    expect(added.single.frames, hasLength(5));
  });

  /// A picture picked from Drive on Android: a working copy, in a folder of
  /// the app's own named by the moment it was made
  /// ([ProviderDocuments.adoptAsWorkingCopy]). ⚠️Inside `runAsync`.
  Future<String> copied(String name, int rgba) async {
    final staged = await writeSolidPng(tempDir, '$name.png', rgba: rgba);
    final copy = ProviderDocuments.adoptAsWorkingCopy(
      ProviderDocument(uri: 'content://drive/$name', name: '$name.png'),
      staged,
    );
    addTearDown(() => ProviderDocuments.letGo(copy));
    return copy;
  }

  // 🗣️H71 (유저 2026-11-24): 「안드 파일임포트시 a1만열리고 그 뒤 a2부터
  // a18까지 연결임포트가 안됨 … 이는 전플랫폼 통일」 — Drive's documents
  // are read through copies, each in a folder of its own. ↩️The copies were
  // stood in for by folders of the person's, which are what tells pictures
  // apart since F-741 (2026-12-22).
  testWidgets('🚨pictures of one run handed in together, each alone in its '
      'folder, still stand as ONE row and come in as one layer (H71)', (
    tester,
  ) async {
    final files = (await tester.runAsync(
      () async => {
        'A1': await copied('A1', 0x112233FF),
        'A2': await copied('A2', 0x112233FF),
        'A3': await copied('A3', 0x445566FF),
      },
    ))!;
    final s = await open(
      tester,
      [files['A1']!, files['A2']!, files['A3']!],
      runs: [files['A1']!],
    );

    expect(
      nameOf(tester, files['A1']!),
      AppText.strings.imRunSpan('A1', 'A3', 3),
    );
    for (final brought in ['A2', 'A3']) {
      expect(
        find.byKey(ValueKey<String>('import-cell-option-${files[brought]}')),
        findsNothing,
        reason: '$brought is A1\'s row\'s — no row of its own',
      );
    }

    final added = await place(tester, s);

    expect(added, hasLength(1), reason: 'one layer for the whole run');
    expect([for (final frame in added.single.frames) frame.name], ['1', '3']);
  });

  // 🗣️H71-Q1 (유저 2026-11-25): 「여러장 골랐을땐 윈도처럼 각 파일 인식해서
  // 묶을것들은 묶도록 되면됨」 — what Windows makes of one folder's mix,
  // made of the same mix handed in a document at a time.
  testWidgets('🚨a mix handed in together, each alone in its folder, is told '
      "apart as a folder's is: each run one row, a picture alone its own "
      '(H71-Q1)', (tester) async {
    final files = (await tester.runAsync(
      () async => {
        'A1': await copied('A1', 0x112233FF),
        'A2': await copied('A2', 0x445566FF),
        'B1': await copied('B1', 0x778899FF),
        'B2': await copied('B2', 0x99AABBFF),
        'C': await copied('C', 0xCCDDEEFF),
      },
    ))!;
    final s = await open(
      tester,
      [for (final path in files.values) path],
      runs: [files['A1']!, files['B1']!, files['C']!],
    );

    expect(
      nameOf(tester, files['A1']!),
      AppText.strings.imRunSpan('A1', 'A2', 2),
    );
    expect(
      nameOf(tester, files['B1']!),
      AppText.strings.imRunSpan('B1', 'B2', 2),
    );
    expect(
      cellText(tester, 'option', files['C']!),
      layerKindDisplayName(LayerKind.bornOfOnePicture),
    );
    for (final brought in ['A2', 'B2']) {
      expect(
        find.byKey(ValueKey<String>('import-cell-option-${files[brought]}')),
        findsNothing,
        reason: "$brought is its run's first row's",
      );
    }

    final added = await place(tester, s);

    expect(
      [for (final layer in added) layer.frames.length],
      unorderedEquals([2, 2, 1]),
      reason: 'a layer for each run, and one for the picture alone',
    );
  });

  testWidgets('a copy picked before the files on the device still runs with '
      'them', (tester) async {
    final (copy, onDevice) = (await tester.runAsync(
      () async => (
        await copied('A1', 0x112233FF),
        [
          await writeSolidPng(tempDir, 'A2.png', rgba: 0x445566FF),
          await writeSolidPng(tempDir, 'A3.png', rgba: 0x778899FF),
        ],
      ),
    ))!;
    await open(tester, [copy, ...onDevice], runs: [copy]);

    expect(nameOf(tester, copy), AppText.strings.imRunSpan('A1', 'A3', 3));
  });

  // 🐛F-741 (Clip Studio's own files, 2026-12-22): it writes a layer a
  // folder, `A/1.png` · `A/2.png` and `B/1.png`, and B's row took A's 2 and 3.
  for (final (why, one, other, files) in [
    (
      'by their numbers alone',
      'A',
      'B',
      const {
        'A': ['1', '2', '3'],
        'B': ['1', '4'],
      },
    ),
    (
      'by one letter',
      'c001',
      'c002',
      const {
        'c001': ['A1', 'A2', 'A5'],
        'c002': ['A1', 'A3'],
      },
    ),
  ]) {
    testWidgets('🚨pictures of two folders of the person\'s, named $why, run '
        'each with their own folder\'s, whichever was handed in first', (
      tester,
    ) async {
      final at = (await tester.runAsync(
        () async => {
          for (final MapEntry(key: folder, value: names) in files.entries)
            folder: [
              for (final name in names)
                await writeSolidPng(
                  await Directory('${tempDir.path}/$folder').create(),
                  '$name.png',
                ),
            ],
        },
      ))!;
      for (final order in [
        [one, other],
        [other, one],
      ]) {
        await open(
          tester,
          [for (final folder in order) ...at[folder]!],
          runs: [for (final folder in order) at[folder]!.first],
        );
        for (final folder in order) {
          final names = files[folder]!;
          expect(
            nameOf(tester, at[folder]!.first),
            AppText.strings.imRunSpan(names.first, names.last, names.length),
            reason: '$folder of $order',
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
  }

  // 🗣️H113 (유저 2026-11-30): 「임포트시 파일이름 앞이 셀이름같은거 없이
  // 번호만 있으면 한레이어로 안묶임 … 숫자가 연결되있으면 연결되도록」 —
  // the user's names, numbers alone, as Drive on Android hands them in
  // ([copied]).
  testWidgets('🚨H113: 0001 · 0002 · 0003 handed in from a provider run as '
      'one row and one layer, named by the picture picked — not by the '
      "working copy's folder", (tester) async {
    final copies = (await tester.runAsync(
      () async => [
        await copied('0001', 0x112233FF),
        await copied('0002', 0x445566FF),
        await copied('0003', 0x778899FF),
      ],
    ))!;
    expect(
      {for (final copy in copies) mediaParentFolderName(copy)},
      hasLength(3),
      reason: '⛔fixture: each copy alone in a folder of its own',
    );
    final s = await open(tester, copies, runs: [copies.first]);
    expect(
      nameOf(tester, copies.first),
      AppText.strings.imRunSpan('0001', '0003', 3),
    );

    final added = await place(tester, s);

    expect(added, hasLength(1), reason: 'one layer for the whole run');
    expect(added.single.name, '0001');
    expect(
      [for (final frame in added.single.frames) frame.name],
      ['1', '2', '3'],
    );
  });

  testWidgets('the row answers for the pictures it brings: sent to the pool, '
      'each is a file of the pool\'s again, a row of its own', (tester) async {
    final files = await writeFolder(tester);
    await open(tester, [files['A1']!, files['A3']!], runs: [files['A1']!]);
    expect(
      find.byKey(ValueKey<String>('import-cell-option-${files['A3']}')),
      findsNothing,
      reason: 'fixture: A3 is A1\'s row\'s',
    );

    // Answered by hand: the rows the pool takes read their files again, and
    // the window does not settle while they are read.
    final cell = find.byKey(
      ValueKey<String>('import-cell-into-${files['A1']}'),
    );
    await tester.ensureVisible(cell);
    await settleLoadedPages(tester);
    await tester.tap(cell);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('import-option-into-pool')),
    );
    expect(
      await settleAsync(
        tester,
        () => find
            .byKey(ValueKey<String>('import-cell-into-${files['A3']}'))
            .evaluate()
            .isNotEmpty,
      ),
      isTrue,
      reason: 'A3 stands as a row again',
    );

    for (final file in ['A1', 'A3']) {
      expect(
        cellText(tester, 'into', files[file]!),
        cellText(tester, 'into', files['A1']!),
        reason: '$file stands as a row of its own, bound for the pool',
      );
    }
  });

  testWidgets('a picture of the run gone by the time Import is pressed is '
      'named in the warnings the status line opens — and the rest of the run '
      'still comes in', (tester) async {
    final files = await writeFolder(tester);
    final s = await open(tester, [files['A1']!]);
    await tester.runAsync(() => File(files['A2']!).delete());

    final added = await place(tester, s);

    expect(added, hasLength(1), reason: 'the run, short of what is gone');
    final notice = await openImportWarnings(tester);
    expect(
      find.descendant(
        of: notice,
        // H72: and why — nothing stands where it was.
        matching: find.text(
          'Could not read the file — no file at its path (1)',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: notice, matching: find.text('A2.png')),
      findsOneWidget,
    );
  });

  // 🗣️F-595 ② (유저 2026-11-16): 「임포트시 이름왼쪽행으로 불리언버튼
  // 만들어서 해제되있으면 임포트버튼 눌렀을때 임포트안하도록. 해제하면 물론
  // 해당 행 비활성화표시도 같이」.
  group('the switch before a row\'s name (F-595 ②)', () {
    Finder switchOf(String path) =>
        find.byKey(ValueKey<String>('import-switch-$path'));

    Color? nameInk(WidgetTester tester, String path) => tester
        .widget<Text>(find.byKey(ValueKey<String>('import-name-$path')))
        .style
        ?.color;

    VoidCallback? importPress(WidgetTester tester) => tester
        .widget<ButtonStyleButton>(
          find.byKey(const ValueKey<String>('import-run-button')),
        )
        .onPressed;

    testWidgets('🚨a row switched off does not come in — not one picture its '
        'run brings — and stands in the window drawn off', (tester) async {
      final files = await writeFolder(tester);
      final s = await open(
        tester,
        [files['A1']!, files['B1']!],
        runs: [files['A1']!],
      );

      await tester.tap(switchOf(files['A1']!));
      await tester.pump();

      expect(
        nameInk(tester, files['A1']!),
        AppColors.text.withValues(alpha: AppColors.offAlpha),
      );
      expect(nameInk(tester, files['B1']!), AppColors.text);

      final added = await place(tester, s);

      expect([for (final layer in added) layer.name], ['B']);
    });

    testWidgets('a press on a selected row\'s switch speaks for the '
        'selection — every row off, and Import has nothing to do', (
      tester,
    ) async {
      final files = await writeFolder(tester);
      await open(
        tester,
        [files['A1']!, files['B1']!],
        runs: [files['A1']!],
      );
      // Swept as the layer rail's rows are (H91).
      await sweepImportRows(tester, from: files['A1']!, to: files['B1']!);
      // A selected row's name wears the accent.
      final off = AppColors.accent.withValues(alpha: AppColors.offAlpha);

      await tester.tap(switchOf(files['B1']!));
      await tester.pump();

      expect(nameInk(tester, files['A1']!), off);
      expect(importPress(tester), isNull);

      await tester.tap(switchOf(files['A1']!));
      await tester.pump();

      expect(nameInk(tester, files['B1']!), AppColors.accent);
      expect(importPress(tester), isNotNull);
    });
  });
}
