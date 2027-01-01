import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kPrimaryButton, kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pixel_verb_settings.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_offset.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/canvas/lent_eyedropper.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show EditorActionIds;
import 'package:anicel/src/ui/widgets/color_swatch_button.dart';
import 'package:anicel/src/ui/widgets/over_the_page.dart';

import '../../helpers/a_session_of_painted_rows.dart' show sweep;
import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/panel_finders.dart' show mainCanvasPanel;
import '../../helpers/shared_pill.dart';
import '../brush_canvas_test_helpers.dart' show eyedropperSwatchColor;

/// 🗣️I-235-Q1 (유저 2026-12-22): 「색고르기창에 스포이트버튼도 추가. 그거누르면
/// 스포이트 도구로 색 고르기 가능. 최대한 기존재료로 법 통일하면서.
/// 색고르기창의 스포이트는 모든 색고르기창에 등장해도됨.」
void main() {
  const a = LayerId('row-a');
  const blank = LayerId('row-blank');
  const left = 0xFFC8280A;
  const right = 0xFF323C46;
  const inHand = 0xFF0C8CE6;
  const chip = ValueKey<String>('shared-replace-target-colour');
  const dropper = ValueKey<String>('color-picker-eyedropper');
  const wheel = ValueKey<String>('color-picker-wheel');

  Project fixture({List<LayerEffect> overTheCut = const []}) {
    final base = createDefaultProject();
    final track = base.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.firstWhere(layerAcceptsBrushInput);
    Layer drawing(LayerId id) {
      final cel = FrameId('${id.value}-0');
      return row.copyWith(
        id: id,
        name: id.value,
        frames: [Frame(id: cel, duration: 1)],
        timeline: {0: TimelineExposure.drawing(cel, length: 1)},
      );
    }

    return base.copyWith(
      tracks: [
        track.copyWith(
          effects: overTheCut,
          cuts: [
            cut.copyWith(
              layers: [
                for (final layer in cut.layers)
                  if (layer.id == row.id) ...[
                    drawing(a),
                    drawing(blank),
                  ] else
                    layer,
              ],
            ),
          ],
        ),
      ],
    );
  }

  EditorWorkspace workspace(WidgetTester tester) =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace));

  BrushToolState hand(WidgetTester tester) =>
      workspace(tester).brushTool!.value;

  Finder groundIn(Finder panel) => find.descendant(
    of: panel,
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is MetaData &&
          identical(widget.metaData, LentEyedropper.ground),
    ),
  );

  /// Where the canvas is seen: the ground its tools stand on.
  Rect groundOf(WidgetTester tester) =>
      tester.getRect(groundIn(mainCanvasPanel()));

  /// The canvas under a point of the screen.
  CanvasPoint under(WidgetTester tester, Offset at) {
    final view = find.byType(InteractiveBrushEditCanvasView).first;
    return tester
        .widget<InteractiveBrushEditCanvasView>(view)
        .viewport
        .viewportOffsetToCanvas(at - tester.getTopLeft(view));
  }

  /// What is seen of the canvas inked in two halves, [left] and [right], the
  /// brush in hand holding [inHand].
  Future<EditorSessionManager> openInked(
    WidgetTester tester, {
    List<LayerEffect> overTheCut = const [],
  }) async {
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(initialProject: fixture(overTheCut: overTheCut)),
      ),
    );
    await tester.pumpAndSettle();
    await openSharedPill(tester);
    final session = workspace(tester).session;
    session.selectLayer(a);
    session.selectFrameIndex(0);
    final coordinator = session.pixelEditing.coordinator!;
    final cel = session.brushFrameKeyForCut(
      session.requireActiveCut,
      a,
      PictureId.first(FrameId('${a.value}-0')),
    );
    final paper = coordinator.currentSurfaceOf(cel);
    final side = paper.tileSize;
    final seen = groundOf(tester);
    final first = under(tester, seen.topLeft);
    final middle = under(tester, seen.center);
    final last = under(tester, seen.bottomRight);
    BitmapTile inked(int argb) {
      final pixels = Uint8List(side * side * 4);
      final bytes = ByteData.sublistView(pixels);
      for (var at = 0; at < pixels.length; at += 4) {
        bytes.setUint32(at, (argb & 0xFFFFFF) << 8 | 0xFF);
      }
      return BitmapTile(size: side, pixels: pixels);
    }

    final halves = (inked(left), inked(right));
    coordinator.restoreSurfaceSnapshot(
      cel,
      paper.putTiles([
        for (var y = first.y ~/ side - 1; y * side < last.y; y += 1)
          for (var x = first.x ~/ side - 1; x * side < last.x; x += 1)
            if (TileCoord(x: x, y: y) case final at
                when paper.containsTileCoord(at))
              (
                coord: at,
                tile: (x + 0.5) * side < middle.x ? halves.$1 : halves.$2,
              ),
      ]),
    );
    workspace(tester).brushTool!.value = hand(tester).copyWith(color: inHand);
    await tester.pumpAndSettle();
    return session;
  }

  /// The canvas inked ([openInked]), and 대상 색 변환's colour window open
  /// over its list — over the inked row, or over a band of it and the blank
  /// one, that one in hand ([row]).
  Future<EditorSessionManager> openTheWindow(
    WidgetTester tester, {
    LayerId row = a,
  }) async {
    addTearDown(
      () => PixelVerbSettings.settings.value = const PixelVerbSettings(),
    );
    final session = await openInked(tester);
    if (row != a) {
      sweep(session, row, from: 0, to: 0, over: a);
      await tester.pumpAndSettle();
      expect(session.activeLayerId, row, reason: '⛔premise');
    }
    final head = find.byKey(
      const ValueKey<String>('shared-colour-edit-button'),
    );
    await tester.ensureVisible(head);
    await tester.pumpAndSettle();
    await tester.tap(head);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(chip));
    await tester.pumpAndSettle();
    expect(find.byKey(wheel), findsOneWidget, reason: '⛔premise');
    expect(hand(tester).tool, CanvasTool.brush, reason: '⛔premise');
    return session;
  }

  /// A point of the canvas seen, [across] of its width and a tenth down.
  Offset onCanvas(WidgetTester tester, double across) {
    final seen = groundOf(tester);
    final at = seen.topLeft + Offset(seen.width * across, seen.height * 0.1);
    expect(OverThePage.at(at), isFalse, reason: '⛔premise: the canvas is seen');
    return at;
  }

  int target() => PixelVerbSettings.settings.value.targetColour;

  testWidgets('its button takes the eyedropper up: a press on the canvas '
      'picks for the window, a drag as it goes, the brush and its colour '
      'untouched — and closing it gives the tool back', (tester) async {
    final session = await openTheWindow(tester);
    final undoable = session.canUndo;
    await tester.tap(find.byKey(dropper));
    await tester.pumpAndSettle();
    expect(hand(tester).tool, CanvasTool.eyedropper);
    expect(tester.appIconButton(find.byKey(dropper)).isSelected, isTrue);

    final press = await tester.startGesture(
      onCanvas(tester, 0.3),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(target(), left);
    await press.moveTo(onCanvas(tester, 0.7));
    await tester.pump();
    expect(target(), right, reason: 'sampled along the drag');
    await press.up();
    await tester.pumpAndSettle();

    expect(find.byKey(wheel), findsOneWidget, reason: 'the window stays');
    expect(hand(tester).color, inHand, reason: 'the pick is the window\'s');
    expect(session.canUndo, undoable, reason: 'and nothing was drawn');

    // On a pill, not on the canvas beside it, which runs under the strips to
    // the window's edge: a press there picks.
    final outside = tester.getTopLeft(
      find.byKey(const ValueKey<String>('top-strip-project-button')),
    ) + const Offset(8, 8);
    await tester.tapAt(outside);
    await tester.pumpAndSettle();
    expect(find.byKey(wheel), findsNothing);
    expect(hand(tester).tool, CanvasTool.brush);
    expect(LentEyedropper.out.value, isFalse);
    expect(target(), right);
  });

  testWidgets('pressed again it puts the eyedropper down, and a press on the '
      'canvas closes the window as any press outside does', (tester) async {
    final session = await openTheWindow(tester);
    final undoable = session.canUndo;
    await tester.tap(find.byKey(dropper));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(dropper));
    await tester.pumpAndSettle();
    expect(hand(tester).tool, CanvasTool.brush);
    expect(tester.appIconButton(find.byKey(dropper)).isSelected, isFalse);

    await tester.tapAt(onCanvas(tester, 0.3));
    await tester.pumpAndSettle();
    expect(find.byKey(wheel), findsNothing);
    expect(target(), PixelVerbSettings.defaultTargetColour);
    expect(session.canUndo, undoable);
  });

  testWidgets('a tool come to hand another way leaves the window without it: '
      'a press on the canvas draws nothing and closes', (tester) async {
    final session = await openTheWindow(tester);
    final undoable = session.canUndo;
    await tester.tap(find.byKey(dropper));
    await tester.pumpAndSettle();
    workspace(tester).brushTool!.value = hand(
      tester,
    ).copyWith(tool: CanvasTool.brush);
    await tester.pumpAndSettle();
    expect(tester.appIconButton(find.byKey(dropper)).isSelected, isFalse);

    await tester.tapAt(onCanvas(tester, 0.3));
    await tester.pumpAndSettle();
    expect(find.byKey(wheel), findsNothing);
    expect(session.canUndo, undoable);
  });

  testWidgets('a press on the list under the window is not one on the canvas '
      'the list covers', (tester) async {
    await openTheWindow(tester);
    await tester.tap(find.byKey(dropper));
    await tester.pumpAndSettle();
    final ground = groundOf(tester);
    final window = tester.getRect(find.byKey(wheel)).inflate(80);
    final uncovered = [
      for (final row in const [
        'shared-replace-colour-button',
        'shared-delete-colour-button',
        'shared-keep-colour-button',
        'shared-clear-pixels-button',
        'shared-binarize-button',
      ])
        tester.getRect(find.byKey(ValueKey<String>(row))).centerRight -
            const Offset(6, 0),
    ].where((at) => ground.contains(at) && !window.contains(at));
    expect(
      uncovered,
      isNotEmpty,
      reason: '⛔premise: a row over the canvas, beside the colour window',
    );

    await tester.tapAt(uncovered.first);
    await tester.pumpAndSettle();
    expect(find.byKey(wheel), findsNothing);
    expect(target(), PixelVerbSettings.defaultTargetColour);
  });

  for (final (name, row) in const [
    ('its row\'s own preview', a),
    ('the preview of a row beside the one in hand', blank),
  ]) {
    testWidgets('under $name it reads what the preview shows '
        'where it was pressed — a drag on one colour stays on that colour, and '
        'the next press is on what it turned into', (tester) async {
      await openTheWindow(tester, row: row);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          const ValueKey<String>(
            '${EditorActionIds.editReplaceTargetColour}-preview',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(chip));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(dropper));
      await tester.pumpAndSettle();

      final press = await tester.startGesture(
        onCanvas(tester, 0.3),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(target(), left);
      for (final across in const [0.31, 0.32, 0.33]) {
        await press.moveTo(onCanvas(tester, across));
        await tester.pump();
        await tester.pump();
        expect(target(), left, reason: '$across');
      }
      await press.up();
      await tester.pumpAndSettle();

      final next = await tester.startGesture(
        onCanvas(tester, 0.32),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(target(), inHand, reason: 'what the preview shows there by then');
      await next.up();
      await tester.pumpAndSettle();
    });
  }

  group('over a picture an edit in flight has turned, not yet written — a '
      'colour window\'s, open', () {
    const turned = 0xFF28A05A;

    /// The row shown whole in [colour], as its layer colour's window shows a
    /// colour turned in it.
    void turnIt(EditorSessionManager session, int colour) =>
        session.layerColors.previewLayersColor([a], main: colour, sub: colour);

    for (final (name, buttons) in const [
      ('the tool\'s press', kPrimaryButton),
      ('a held button\'s press', kSecondaryButton),
    ]) {
      testWidgets('$name picks the colour the canvas shows', (tester) async {
        final session = await openInked(tester);
        final written = session.requireActiveCut;
        turnIt(session, turned);
        if (buttons == kPrimaryButton) {
          workspace(tester).brushTool!.value = hand(
            tester,
          ).copyWith(tool: CanvasTool.eyedropper);
        }
        await tester.pump();

        final press = await tester.startGesture(
          onCanvas(tester, 0.3),
          kind: PointerDeviceKind.mouse,
          buttons: buttons,
        );
        await tester.pump();
        expect(hand(tester).color, turned);
        await press.up();
        await tester.pump();
        expect(session.requireActiveCut, same(written), reason: '⛔premise');
      });

      testWidgets('$name whose picks turn the picture reads it as it was '
          'pressed on till it lifts, and so does the swatch', (tester) async {
        final session = await openInked(tester);
        final picked = <int>[];
        LentEyedropper.takeUp((colour) {
          picked.add(colour);
          turnIt(session, colour == left ? turned : left);
        });
        addTearDown(LentEyedropper.putDown);
        await tester.pump();

        final press = await tester.startGesture(
          onCanvas(tester, 0.3),
          kind: PointerDeviceKind.mouse,
          buttons: buttons,
        );
        await tester.pump();
        for (final across in const [0.31, 0.32, 0.33]) {
          await press.moveTo(onCanvas(tester, across));
          await tester.pump();
          expect(eyedropperSwatchColor(tester), left, reason: '$across');
        }
        expect(picked, [left, left, left, left]);
        await press.up();
        await tester.pump();
        if (buttons == kPrimaryButton) {
          // The eyedropper is in hand still, and its swatch on what is
          // shown now.
          await press.moveTo(onCanvas(tester, 0.34));
          await tester.pump();
          expect(eyedropperSwatchColor(tester), turned);
        }

        // The next press is on what is shown by then — a button let go has
        // taken the eyedropper from the window, and picks for the brush.
        final next = await tester.startGesture(
          onCanvas(tester, 0.32),
          kind: PointerDeviceKind.mouse,
          buttons: buttons,
        );
        await tester.pump();
        expect(
          buttons == kPrimaryButton ? picked.last : hand(tester).color,
          turned,
        );
        await next.up();
        await tester.pumpAndSettle();
      });
    }
  });

  testWidgets('the V row\'s fx turn what a press picks, as they turn the '
      'canvas', (tester) async {
    await openInked(
      tester,
      overTheCut: [
        LayerEffect(
          id: const EffectId('over'),
          kind: EffectKind.brightnessContrast,
          parameters: {'brightness': EffectParameter(value: 100)},
        ),
      ],
    );
    workspace(tester).brushTool!.value = hand(
      tester,
    ).copyWith(tool: CanvasTool.eyedropper);
    await tester.pump();

    final press = await tester.startGesture(
      onCanvas(tester, 0.3),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(hand(tester).color, 0xFFFFFFFF);
    await press.up();
    await tester.pumpAndSettle();
  });

  testWidgets('with no canvas to pick from it is there and dim', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ColorSwatchButton(
              keyValue: 'probe-color-button',
              color: left,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('probe-color-button')));
    await tester.pumpAndSettle();
    expect(tester.appIconButton(find.byKey(dropper)).onPressed, isNull);
  });
}
