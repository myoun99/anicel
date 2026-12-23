// EACH ROW IS GIVEN ITS COLOUR LABEL (H96). 🗣️유저 2026-11-26: 「임포트창에
// 색라벨 만들어서 레이어로 생성될때 활성화해서 정해서 임포트할수있게. 그러고
// s를 작감으로 한다던가 우리가 알아낸 규칙으로 기본값 지정시켜주도록. 생
// 기본은 라벨없음 그대로」.
//
// A row of the import window wears the timeline rail's own label chip after
// its switch: it starts where the naming rules put it, is picked with the
// rail's own picker — for the selection when the pressed row is in it — and
// lands on the row the file makes. A row that makes no row wears it off.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/label_words.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show LayerMarkChip, layerStepLabel;
import 'package:anicel/src/ui/widgets/boolean_dot.dart';

import '../../helpers/import_rows.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-h96-window');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  /// `A1s` · `B1` · `C1` · `_BG` in a 원화 folder, by name.
  Future<Map<String, String>> aKeyFolder(WidgetTester tester) async =>
      (await tester.runAsync(() async {
        final folder = await Directory(
          '${tempDir.path}${Platform.pathSeparator}csm_13_085_gen',
        ).create();
        return {
          for (final (index, name) in ['A1s', 'B1', 'C1', '_BG'].indexed)
            name: await writeSolidPng(
              folder,
              '$name.png',
              rgba: 0x10203000 + index * 0x10 + 0xF,
            ),
        };
      }))!;

  Finder chipOf(String path) => find.byWidgetPredicate(
    (widget) => widget is LayerMarkChip && widget.layerId == LayerId(path),
  );

  LayerMarkChip chip(WidgetTester tester, String path) =>
      tester.widget<LayerMarkChip>(chipOf(path));

  /// A flyout's open or close, played out: the preview beside the table
  /// keeps drawing, so the window never settles.
  Future<void> flyout(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// The window on [paths], its [rows] up — a row each, where not said.
  Future<EditorSessionManager> open(
    WidgetTester tester,
    List<String> paths, {
    List<String>? rows,
    bool poolOnly = false,
  }) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportDialog(
            session: s,
            initialPaths: paths,
            poolOnly: poolOnly,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      await settleAsync(
        tester,
        () => (rows ?? paths).every(
          (path) => chipOf(path).evaluate().isNotEmpty,
        ),
        step: const Duration(milliseconds: 50),
      ),
      isTrue,
      reason: '⛔fixture: every row is up',
    );
    return s;
  }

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

  const keyDrawing = LayerMark(process: LayerProcess.key);
  const keyCorrected = LayerMark(
    process: LayerProcess.key,
    revise: LayerRevise.animationDirector,
  );
  // 🗣️H96-Q2: a background is LO 소재 — written 미술LO, the label a new
  // image row is born with (H103).
  const layoutPicture = LayerMark(process: LayerProcess.art);

  testWidgets('each row starts where its name puts it — the folder\'s 원화, '
      'its s 작감, a background 미술LO — and its row lands so', (
    tester,
  ) async {
    final files = await aKeyFolder(tester);
    final s = await open(tester, files.values.toList());

    expect(chip(tester, files['A1s']!).mark, keyCorrected);
    expect(chip(tester, files['B1']!).mark, keyDrawing);
    expect(chip(tester, files['_BG']!).mark, layoutPicture);
    for (final path in files.values) {
      expect(chip(tester, path).isVisible, isTrue, reason: path);
    }

    final added = await place(tester, s);
    LayerMark landed(String name) =>
        added.singleWhere((layer) => layer.name == name).mark;
    // Its s is in the label, so not in the name (유저 2026-12-20).
    expect(landed('A'), keyCorrected);
    expect(landed('B'), keyDrawing);
    expect(landed('_BG'), layoutPicture);
  });

  // 🗣️F-392 (유저 2026-10-17): 「숫자뒤 s가 붙은거끼리 이어져야함」 · 유저
  // 2026-12-20: 「라벨로 표시하는게 우리 컨셉이니 심플하게 A만 두는거야」.
  testWidgets('🎯A1 · A2 and A1s · A2s are two rows of one name, and the '
      'label tells them apart', (tester) async {
    final paths = (await tester.runAsync(() async {
      final folder = await Directory(
        '${tempDir.path}${Platform.pathSeparator}csm_13_085_gen',
      ).create();
      return [
        for (final (index, name) in ['A1', 'A2', 'A1s', 'A2s'].indexed)
          await writeSolidPng(
            folder,
            '$name.png',
            rgba: 0x10203000 + index * 0x10 + 0xF,
          ),
      ];
    }))!;
    final s = await open(tester, [paths[0], paths[2]]);

    final added = await place(tester, s);

    expect(
      [
        for (final layer in added)
          (layer.name, layer.mark, '${[for (final f in layer.frames) f.name]}'),
      ],
      unorderedEquals([
        ('A', keyDrawing, '[1, 2]'),
        ('A', keyCorrected, '[1, 2]'),
      ]),
    );
  });

  testWidgets('a label picked on a selected row is picked for the selection '
      '— and the row left out of it keeps its own', (tester) async {
    final files = await aKeyFolder(tester);
    final s = await open(tester, files.values.toList());

    // Swept as the layer rail's rows are (H91).
    await sweepImportRows(tester, from: files['A1s']!, to: files['B1']!);
    await tester.tap(find.named('import-layer-mark-${files['A1s']}'));
    await flyout(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('layer-mark-option-none')),
    );
    await flyout(tester);

    expect(chip(tester, files['A1s']!).mark, LayerMark.none);
    expect(chip(tester, files['B1']!).mark, LayerMark.none);
    expect(chip(tester, files['C1']!).mark, keyDrawing, reason: 'not selected');

    final added = await place(tester, s);
    expect({for (final layer in added) layer.name: layer.mark}, {
      // With no label to say it, the s is the name's.
      'As': LayerMark.none,
      'B': LayerMark.none,
      'C': keyDrawing,
      '_BG': layoutPicture,
    });
  });

  testWidgets('a label picked for the selection passes the selected row that '
      'makes no row, as a column\'s answer passes a row it does not ask', (
    tester,
  ) async {
    final files = await aKeyFolder(tester);
    await open(tester, files.values.toList());
    await tester.tap(
      find.byKey(ValueKey<String>('import-cell-into-${files['C1']}')),
    );
    await flyout(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('import-option-into-pool')),
    );
    await flyout(tester);
    expect(
      chip(tester, files['C1']!).isVisible,
      isFalse,
      reason: '⛔fixture: C1 only goes into the pool',
    );

    // Swept as the layer rail's rows are (H91).
    await sweepImportRows(tester, from: files['A1s']!, to: files['C1']!);
    await tester.tap(find.named('import-layer-mark-${files['A1s']}'));
    await flyout(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('layer-mark-option-none')),
    );
    await flyout(tester);

    expect(chip(tester, files['A1s']!).mark, LayerMark.none);
    expect(chip(tester, files['C1']!).mark, keyDrawing);
  });

  // 🗣️a-correction-is-known-by-more-than-one-suffix (유저 2026-12-22):
  // 「나중에 임포트창에서 접미사 발견되면? … 작감으로 인식할 접미사같은거
  // 만들어서」 — and -Q1, 「추천대로」: a switch at the top of the list.
  group('a suffix nobody has', () {
    /// `A1zz` · `B1zz` · `C1` · `D1s`, or [names], in a 원화 folder, by
    /// name.
    Future<Map<String, String>> aFolderOfZz(
      WidgetTester tester, [
      List<String> names = const ['A1zz', 'B1zz', 'C1', 'D1s'],
    ]) async =>
        (await tester.runAsync(() async {
          final folder = await Directory(
            '${tempDir.path}${Platform.pathSeparator}csm_13_085_gen',
          ).create();
          return {
            for (final (index, name) in names.indexed)
              name: await writeSolidPng(
                folder,
                '$name.png',
                rgba: 0x10203000 + index * 0x10 + 0xF,
              ),
          };
        }))!;

    const directed = LayerMark(
      process: LayerProcess.key,
      revise: LayerRevise.direction,
    );

    Future<void> press(WidgetTester tester, String key) async {
      await tester.tap(find.byKey(ValueKey<String>(key)));
      await flyout(tester);
    }

    Future<void> openTheList(WidgetTester tester, String path) async {
      await tester.tap(find.named('import-layer-mark-$path'));
      await flyout(tester);
    }

    Future<void> pick(WidgetTester tester, LayerMark mark) async {
      await press(tester, 'layer-mark-stage-${mark.process!.jsonValue}');
      await press(tester, 'layer-mark-option-${mark.keySlug}');
    }

    BooleanDotButton keeper(WidgetTester tester) =>
        tester.widget<BooleanDotButton>(
          find.ancestor(
            of: find.byKey(
              const ValueKey<String>('import-keep-suffix-switch'),
            ),
            matching: find.byType(BooleanDotButton),
          ),
        );

    testWidgets('🎯kept with the correction picked, every row that wears it '
        'is that correction\'s — one undo step of the work\'s — and it lands '
        'so', (tester) async {
      final files = await aFolderOfZz(tester);
      final s = await open(tester, files.values.toList());
      expect(chip(tester, files['A1zz']!).mark, keyDrawing);
      expect(chip(tester, files['B1zz']!).mark, keyDrawing);

      await openTheList(tester, files['A1zz']!);
      expect(find.text(AppText.strings.imKeepSuffixOf('zz')), findsOneWidget);
      expect(keeper(tester).value, isFalse, reason: 'off as the list opens');
      await press(tester, 'import-keep-suffix-switch');
      expect(keeper(tester).value, isTrue, reason: 'and the list stays up');
      await pick(tester, directed);

      expect(chip(tester, files['A1zz']!).mark, directed);
      expect(chip(tester, files['B1zz']!).mark, directed);
      expect(chip(tester, files['C1']!).mark, keyDrawing);
      expect(chip(tester, files['D1s']!).mark, keyCorrected);
      final words = s.projectSettings.labelWords;
      expect(words, LabelWords.none.knownAlsoBy(LayerRevise.direction, 'zz'));

      final added = await place(tester, s);
      expect(
        {for (final layer in added) (layer.name, layer.mark)},
        {
          ('A', directed),
          ('B', directed),
          ('C', keyDrawing),
          ('D', keyCorrected),
        },
      );
      // The steps themselves: the session's undo may walk to where an edit
      // was made before it takes it back.
      s.historyManager.undo();
      expect(s.projectSettings.labelWords, words, reason: 'the import\'s own');
      s.historyManager.undo();
      expect(s.projectSettings.labelWords, LabelWords.none);
      expect(s.historyManager.canUndo, isFalse);
    });

    testWidgets('is kept by nothing but the switch and a correction — a list '
        'opened again has it off, and a stage\'s own material keeps none', (
      tester,
    ) async {
      final files = await aFolderOfZz(tester);
      final s = await open(tester, files.values.toList());

      await openTheList(tester, files['A1zz']!);
      await pick(tester, directed);
      expect(s.projectSettings.labelWords, LabelWords.none);
      expect(chip(tester, files['A1zz']!).mark, directed);
      expect(chip(tester, files['B1zz']!).mark, keyDrawing);

      await openTheList(tester, files['B1zz']!);
      await press(tester, 'import-keep-suffix-switch');
      await pick(tester, keyDrawing);
      expect(s.projectSettings.labelWords, LabelWords.none);

      await openTheList(tester, files['B1zz']!);
      expect(keeper(tester).value, isFalse);
      await pick(tester, directed);
      expect(s.projectSettings.labelWords, LabelWords.none);
    });

    testWidgets('the switch stands in every list and is dead where there is '
        'nothing to keep: no suffix, or one that is somebody\'s, whose the '
        'row says', (tester) async {
      final files = await aFolderOfZz(tester);
      await open(tester, files.values.toList());
      final head = find.byKey(const ValueKey<String>('import-keep-suffix'));

      await openTheList(tester, files['A1zz']!);
      final stood = tester.getSize(head);
      expect(keeper(tester).onChanged, isNotNull);
      await press(tester, 'layer-mark-option-none');

      await openTheList(tester, files['C1']!);
      expect(find.text(AppText.strings.imKeepSuffix), findsOneWidget);
      expect(keeper(tester).onChanged, isNull);
      expect(tester.getSize(head).height, stood.height);
      await press(tester, 'layer-mark-option-none');

      await openTheList(tester, files['D1s']!);
      expect(
        find.text(
          AppText.strings.imSuffixIs(
            's',
            layerStepLabel(LayerRevise.animationDirector),
          ),
        ),
        findsOneWidget,
      );
      expect(keeper(tester).onChanged, isNull);
      expect(tester.getSize(head).height, stood.height);
    });

    testWidgets('🎯the work\'s letters changed while the window stands — '
        '「색 라벨 설정」 over it — read every row again, one answered in '
        'another column too; a label picked by hand stays, and a take picked '
        'by hand goes on with what is read', (tester) async {
      final files = await aFolderOfZz(tester);
      final s = await open(tester, files.values.toList());
      // A1zz is answered in another column, B1zz's label is picked.
      await press(tester, 'import-switch-${files['A1zz']}');
      await openTheList(tester, files['B1zz']!);
      await press(tester, 'layer-mark-option-none');
      await tester.tap(find.named('import-layer-take-${files['A1zz']}'));
      await flyout(tester);
      await press(tester, 'layer-take-option-2');
      expect(chip(tester, files['A1zz']!).mark, keyDrawing.withTake(2));

      s.projectSettings.setLabelWords(
        LabelWords.none.knownAlsoBy(LayerRevise.direction, 'zz'),
      );
      await tester.pump();

      expect(chip(tester, files['A1zz']!).mark, directed.withTake(2));
      expect(chip(tester, files['B1zz']!).mark, LayerMark.none);
      expect(chip(tester, files['C1']!).mark, keyDrawing);
    });

    testWidgets('🎯and which pictures run together: a letter nobody has is a '
        'cel\'s slipped in on the row of its number, and a correction\'s has '
        'a row of its own', (tester) async {
      final files = await aFolderOfZz(tester, const [
        'A1',
        'A2',
        'A3',
        'A1z',
        'A2z',
      ]);
      final s = await open(
        tester,
        files.values.toList(),
        rows: [files['A1']!],
      );
      final corrected = chipOf(files['A1z']!);
      final reading = find.byKey(
        ValueKey<String>('import-reading-${files['A1']!}'),
      );
      expect(
        await settleAsync(
          tester,
          () => reading.evaluate().isEmpty,
          step: const Duration(milliseconds: 50),
        ),
        isTrue,
        reason: '⛔premise: every size read, the run is the one measured',
      );
      expect(chip(tester, files['A1']!).mark, keyDrawing);
      expect(corrected, findsNothing, reason: 'its 1z and 2z');

      s.projectSettings.setLabelWords(
        LabelWords.none.knownAlsoBy(LayerRevise.direction, 'z'),
      );
      await tester.pump();
      expect(corrected, findsOneWidget);

      final added = await place(tester, s);
      expect(
        {
          for (final layer in added)
            (layer.name, layer.mark, layer.frames.length),
        },
        {('A', keyDrawing, 3), ('A', directed, 2)},
      );
    });

    testWidgets('🎯a suffix on a few of the numbers has a row to be kept from',
        (tester) async {
      final files = await aFolderOfZz(tester, const [
        'A1',
        'A2',
        'A3',
        'A1zz',
        'A2zz',
      ]);
      final s = await open(
        tester,
        files.values.toList(),
        rows: [files['A1']!, files['A1zz']!],
      );
      await openTheList(tester, files['A1zz']!);
      await press(tester, 'import-keep-suffix-switch');
      await pick(tester, directed);

      final added = await place(tester, s);
      expect(
        {
          for (final layer in added)
            (layer.name, layer.mark, layer.frames.length),
        },
        {('A', keyDrawing, 3), ('A', directed, 2)},
      );
    });
  });

  testWidgets('a row that makes no row — every row of a pool\'s door — wears '
      'its label off, and a press on it opens nothing', (tester) async {
    final files = await aKeyFolder(tester);
    await open(tester, [files['A1s']!], poolOnly: true);

    expect(chip(tester, files['A1s']!).isVisible, isFalse);
    expect(
      chip(tester, files['A1s']!).mark,
      keyCorrected,
      reason: 'its slot kept, its label said',
    );
    await tester.tap(
      find.named('import-layer-mark-${files['A1s']}'),
      warnIfMissed: false,
    );
    await flyout(tester);
    expect(
      find.byKey(const ValueKey<String>('layer-mark-option-none')),
      findsNothing,
    );
  });
}
