import 'dart:io';

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/cel_layer_preset.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/import/import_destination.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart' show EffectKind;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/dialogs/inner_layer_preset_window.dart'
    show innerLayerWords;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectGroupLaneId;

import '../../helpers/named_finders.dart';
import '../../helpers/panel_finders.dart' show visibleCanvasPoint;
import '../../helpers/the_layer_panel.dart';
import '../../helpers/wait_window.dart' show windowBehind;
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️I-205 ④ (유저 2026-12-09 「참조레이어도 브러시같은거 사용시 자동
/// 래스터라이즈? 클튜처럼」) and its Q2 (「애초에 펜 댈때 바로 안그려져도됨.
/// 애초에 그런거 아니어도 전부 펜 대면 한번 대기창뜨도록」): a stroke on a
/// reference row rasterizes it — behind the wait window, the reference
/// header's one press, one undo step — and draws nothing; the next stroke
/// draws.
///
/// 🗣️F-699 (유저 2026-12-12): 「참조된 상태입니다. 래스터라이즈하겠습니까?
/// 라고 띄우고」 — asked first, and a yes alone rasterizes. ↩️At once.
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-pen-reference');
  });
  tearDown(() {
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
    deleteTempQuietly(tempDir);
  });

  const window = ValueKey<String>('reference-rasterize-progress');
  const ask = ValueKey<String>('reference-stroke-rasterize-ask');
  const yes = ValueKey<String>('reference-stroke-rasterize-yes');
  const no = ValueKey<String>('reference-stroke-rasterize-no');

  /// The app open on a cut whose active row is a reference to a picture as
  /// large as the canvas, so a press on the canvas is a press on it.
  Future<(EditorSessionManager, LayerId)> openOnAReference(
    WidgetTester tester,
  ) async {
    AppInput.settings.value = AppInput.settings.value.copyWith(
      touchDragOneFinger: CanvasTouchDragAction.draw,
    );
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    final canvas = session.requireActiveCut.canvasSize;
    await tester.runAsync(() async {
      await session.importDoors.importImageFile(
        path: await writeSolidPng(
          tempDir,
          'bg.png',
          width: canvas.width,
          height: canvas.height,
        ),
        destination: ImportDestination.activeCutLayer,
        copyIntoProject: false,
      );
    });
    await tester.pumpAndSettle();
    final row = session.requireActiveCut.layers
        .firstWhere((layer) => layer.mediaReference != null)
        .id;
    session.selectLayer(row);
    await tester.pumpAndSettle();
    return (session, row);
  }

  Layer rowOf(EditorSessionManager session, LayerId id) =>
      session.requireActiveCut.layers.firstWhere((layer) => layer.id == id);

  /// A pen press, a short drag and a lift.
  Future<void> stroke(WidgetTester tester) async {
    final press = await tester.startGesture(
      visibleCanvasPoint(tester),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    await press.moveBy(const Offset(40, 30));
    await tester.pump();
    await press.up();
    await tester.pump();
  }

  testWidgets('🗣️a stroke on a reference row asks, and on a yes rasterizes '
      'it behind the wait window and draws nothing — ONE undo step — and '
      'the next one draws', (tester) async {
    final (session, row) = await openOnAReference(tester);
    final steps = session.historyManager.undoCount;

    await stroke(tester);
    await tester.pump();
    expect(find.byKey(ask), findsOneWidget, reason: 'F-699: it asks first');
    expect(
      find.text(AppText.strings.referenceStrokeRasterizeAsk),
      findsOneWidget,
    );
    expect(
      (
        rowOf(session, row).mediaReference != null,
        session.historyManager.undoCount,
      ),
      (true, steps),
      reason: 'nothing rasterized while it asks',
    );

    // A still's rasterize is a step on the frame clock: the window is up
    // for its one frame and goes with it ([windowBehind] reads it there).
    final name = rowOf(session, row).name;
    final stood = await windowBehind(
      tester,
      () => tester.tap(find.byKey(yes)),
    );
    expect(stood?.windowKey, window, reason: '「한번 대기창」');
    expect(stood?.title, name, reason: 'the row it rasterizes, by name');

    expect(rowOf(session, row).mediaReference, isNull);
    expect(
      session.historyManager.undoCount,
      steps + 1,
      reason: 'the rasterize alone: 「펜 댈때 바로 안그려져도됨」',
    );
    expect(
      find.text(AppText.strings.noticeLayerNotDrawable),
      findsNothing,
      reason: 'the press is not refused any more',
    );

    await stroke(tester);
    await tester.pumpAndSettle();
    expect(
      session.historyManager.undoCount,
      steps + 2,
      reason: 'LIVENESS — the row takes the next stroke',
    );

    session.historyManager.undo();
    session.historyManager.undo();
    expect(rowOf(session, row).mediaReference, isNotNull);
  });

  // 상담 2026-12-31 (card inner-layers-are-proven-from-every-side ③-나): what
  // a file shows is laid in the layer a cel is born with, and a cel that held
  // others — that one merged away — showed the file before for good.
  for (final (press, door) in [
    ('the layer panel\'s ＋', 'layers-inner-add'),
    ('its 복제', 'inner-layer-duplicate'),
  ]) {
    testWidgets('🎯another layer in a cel that shows a file, by $press, asks '
        'the same: a no leaves both as they were, a yes rasterizes it and '
        'puts the layer in', (tester) async {
      final (session, row) = await openOnAReference(tester);
      await openTheLayerPanel(tester);
      int layersNow() =>
          rowOf(session, row).frames.single.layers.layers.length;
      final cel = rowOf(session, row).frames.single.id;
      final ofAnInnerRow = door == 'inner-layer-duplicate';
      if (ofAnInnerRow) {
        // The rows of a cel's layers are there from two on.
        session.celLayers.add(row, cel);
        await tester.pumpAndSettle();
      }
      final layers = layersNow();
      final steps = session.historyManager.undoCount;
      Future<void> pressIt() async {
        if (ofAnInnerRow) {
          final line = find.named('layers-cel-row-$row-$cel-0');
          await tester.ensureVisible(line);
          await tester.pumpAndSettle();
          await tester.tap(line, buttons: kSecondaryButton);
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(ValueKey<String>(door)));
        await tester.pump();
        if (!ofAnInnerRow) {
          // The ＋ opens the list of what it makes (F-762).
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const ValueKey<String>('layers-inner-add-layer')),
          );
          await tester.pump();
        }
        expect(find.byKey(ask), findsOneWidget);
      }

      await pressIt();
      await tester.tap(find.byKey(no));
      await tester.pumpAndSettle();
      expect(
        (
          rowOf(session, row).mediaReference != null,
          layersNow(),
          session.historyManager.undoCount,
        ),
        (true, layers, steps),
      );

      await pressIt();
      await windowBehind(tester, () => tester.tap(find.byKey(yes)));
      await tester.pumpAndSettle();
      expect(
        (rowOf(session, row).mediaReference, layersNow()),
        (null, layers + 1),
      );
    });
  }

  testWidgets('🎯a preset of inner layers goes over the picture a rasterized '
      'file left, and not in its place', (tester) async {
    final (session, row) = await openOnAReference(tester);
    await stroke(tester);
    await tester.pump();
    await windowBehind(tester, () => tester.tap(find.byKey(yes)));
    await tester.pumpAndSettle();
    session.celLayerPresetVerbs.putOn(
      CelLayerPreset(
        id: 'p',
        name: 'P',
        layers: CelLayers(nodes: const [CelLayer(number: 1, name: 'lines')]),
      ),
      nameOf: innerLayerWords,
    );
    expect(
      [
        for (final layer
            in rowOf(session, row).frames.single.layers.layers)
          layer.name,
      ],
      [null, 'lines'],
    );
  });

  testWidgets('🗣️a no leaves the row a reference, and no step taken '
      '(F-699)', (tester) async {
    final (session, row) = await openOnAReference(tester);
    final steps = session.historyManager.undoCount;

    await stroke(tester);
    await tester.pump();
    await tester.tap(find.byKey(no));
    await tester.pumpAndSettle();

    expect(find.byKey(ask), findsNothing);
    expect(
      (
        rowOf(session, row).mediaReference != null,
        session.historyManager.undoCount,
      ),
      (true, steps),
    );
  });

  testWidgets('⛔a stroke on a PROPERTY LANE of a reference row rasterizes '
      'nothing — the lane takes no stroke, and is not the row (F-196)', (
    tester,
  ) async {
    final (session, row) = await openOnAReference(tester);
    // An fx with nothing of its own on the canvas, so the press is the
    // tool's to refuse — the transform's lane wears the row's box, and a
    // blur's its mark in the paper's middle, which take a drag as theirs.
    session.effectsAndFx.addEffectToActiveLayer(EffectKind.levels);
    await tester.pumpAndSettle();
    final levels = rowOf(session, row).effects
        .firstWhere((effect) => effect.kind == EffectKind.levels)
        .id;
    session.standOnRow(LaneRowAddress(row, effectGroupLaneId(levels)));
    await tester.pumpAndSettle();

    var said = false;
    final stood = await windowBehind(tester, () async {
      final press = await tester.startGesture(
        visibleCanvasPoint(tester),
        kind: PointerDeviceKind.stylus,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      said = tester.any(find.text(AppText.strings.noticeLayerNotDrawable));
      await press.up();
      await tester.pump();
    });
    await tester.pumpAndSettle();

    expect(said, isTrue, reason: 'LIVENESS — the tool heard the press');
    expect(stood, isNull);
    expect(rowOf(session, row).mediaReference, isNotNull);
  });

  testWidgets('⛔a HIDDEN reference row says it is hidden and rasterizes '
      'nothing — the eye is asked before the rasterize', (tester) async {
    final (session, row) = await openOnAReference(tester);
    session.layerSwitches.toggleLayerVisibility(row);
    await tester.pumpAndSettle();
    final steps = session.historyManager.undoCount;

    var said = false;
    final stood = await windowBehind(tester, () async {
      final press = await tester.startGesture(
        visibleCanvasPoint(tester),
        kind: PointerDeviceKind.stylus,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      said = tester.any(find.text(AppText.strings.noticeLayerHidden));
      await press.up();
      await tester.pump();
    });
    await tester.pumpAndSettle();

    expect(said, isTrue);
    expect(stood, isNull, reason: 'no window: nothing is rasterized');

    expect(rowOf(session, row).mediaReference, isNotNull);
    expect(session.historyManager.undoCount, steps);
  });
}
