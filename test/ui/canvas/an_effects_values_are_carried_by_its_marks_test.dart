import 'dart:typed_data';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_offset.dart';
import 'package:anicel/src/ui/canvas/row_transform_box.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';
import 'package:anicel/src/ui/widgets/color_swatch_button.dart';
import 'package:anicel/src/ui/widgets/handle_mark.dart';

import '../../helpers/fx_plugin_file.dart';

/// The cel [cel] of [row] inked in two halves about the paper's middle.
void _ink(
  EditorSessionManager s,
  LayerId row,
  FrameId cel, {
  required int left,
  required int right,
}) {
  final coordinator = s.pixelEditing.coordinator!;
  final key = s.brushFrameKeyForCut(
    s.requireActiveCut,
    row,
    PictureId.first(cel),
  );
  final paper = coordinator.currentSurfaceOf(key);
  final side = paper.tileSize;
  BitmapTile inked(int Function(int x) argbAt) {
    final pixels = Uint8List(side * side * 4);
    final bytes = ByteData.sublistView(pixels);
    for (var at = 0; at < side * side; at += 1) {
      bytes.setUint32(at * 4, (argbAt(at % side) & 0xFFFFFF) << 8 | 0xFF);
    }
    return BitmapTile(size: side, pixels: pixels);
  }

  final middle = defaultCutCanvasSize.width ~/ 2;
  coordinator.restoreSurfaceSnapshot(
    key,
    paper.putTiles([
      for (var y = 0; y * side < defaultCutCanvasSize.height; y += 1)
        for (var x = 0; x * side < defaultCutCanvasSize.width; x += 1)
          (
            coord: TileCoord(x: x, y: y),
            tile: inked((at) => x * side + at < middle ? left : right),
          ),
    ]),
  );
}

/// 🗣️the-fx-system-grows-with-its-users-Q1 (유저 2026-12-29): 「캔버스에서
/// 최대한 조작하게하고싶어서. 물론 … 헤더에 섰을때 얘기지만」 — an effect's
/// lengths, angles and softnesses are carried on the canvas by a mark each,
/// where the canvas shows the row: here in a folder that shows it twice as
/// large, so a hand's hundred pixels are fifty of the value's. What is of no
/// place — a share, a colour, a colour to take — is at the picture's foot.
void main() {
  const folder = LayerId('em-folder');
  const row = LayerId('em-row');
  const cel = FrameId('em-cel');
  const id = EffectId('em-fx');
  final centre = CanvasPoint(
    x: defaultCutCanvasSize.width / 2,
    y: defaultCutCanvasSize.height / 2,
  );

  EditorSessionManager sessionOf(LayerEffect effect, String? value) {
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('em-project'),
        name: 'Marks',
        createdAt: DateTime.utc(2026),
        tracks: [
          Track(
            id: const TrackId('em-track'),
            name: 'Video Track',
            cuts: [
              Cut(
                id: const CutId('em-cut'),
                name: 'em-cut',
                duration: defaultCutDuration,
                canvasSize: defaultCutCanvasSize,
                layers: [
                  Layer(
                    id: row,
                    name: 'A',
                    folderId: folder,
                    frames: [Frame(id: cel, name: 'c', duration: 1)],
                    timeline: const {
                      0: TimelineExposure.drawing(cel, length: 12),
                    },
                    effects: [effect],
                  ),
                  createFolderLayer(id: folder, name: 'F').copyWith(
                    transformTrack: TransformTrack(
                      keyframes: {
                        0: TransformPose.uniform(center: centre, zoom: 2),
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(s.dispose);
    s.playbackRig.prerenderScheduler.beginInputHold();
    s
      ..selectLayer(row)
      ..selectFrameIndex(0)
      ..standOnRow(
        LaneRowAddress(
          row,
          value == null ? effectGroupLaneId(id) : effectLaneId(id, value),
        ),
      );
    return s;
  }

  Future<void> pumpArea(WidgetTester tester, EditorSessionManager s) async {
    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final cameraView = ValueNotifier<bool>(false);
    final cameraDim = ValueNotifier<double>(0.5);
    addTearDown(brushTool.dispose);
    addTearDown(cameraView.dispose);
    addTearDown(cameraDim.dispose);
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorCanvasArea(
            session: s,
            brushToolState: brushTool,
            cameraViewEnabled: cameraView,
            cameraDimOpacity: cameraDim,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// The test's own epilogue: the edit's timers run out.
  Future<void> wrapUp(WidgetTester tester) async {
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  RowTransformBox box(WidgetTester tester) =>
      tester.widget<RowTransformBox>(find.byType(RowTransformBox));

  LayerEffect effectOf(EditorSessionManager s) =>
      s.layerById(row)!.effects.single;

  double valueOf(EditorSessionManager s, String value) {
    final track = effectOf(s).parameterOf(value).track;
    return track.keyAt(0)?.value ?? effectOf(s).parameterOf(value).value;
  }

  /// Where mark [index] is drawn, on screen.
  Offset markOnScreen(WidgetTester tester, int index) {
    final mark = box(tester).marks[index];
    return tester.getTopLeft(find.byType(RowTransformBox)) +
        box(tester).viewport.canvasToViewportOffset(mark.at) +
        mark.aside;
  }

  /// Mark [index] taken where it is drawn and carried along [path], each a
  /// step of the paper's own pixels from the last.
  Future<void> carry(
    WidgetTester tester,
    int index,
    List<Offset> path, {
    void Function()? held,
  }) async {
    final hand = await tester.startGesture(
      markOnScreen(tester, index),
      kind: PointerDeviceKind.mouse,
    );
    final viewport = box(tester).viewport;
    Offset onScreen(double x, double y) =>
        viewport.canvasToViewportOffset(CanvasPoint(x: x, y: y));
    for (final step in path) {
      // The folder shows the paper twice as large.
      await hand.moveBy(
        onScreen(2 * step.dx, 2 * step.dy) - onScreen(0, 0),
      );
      await tester.pump();
    }
    held?.call();
    await hand.up();
    await tester.pump();
  }

  LayerEffect spherized(double radius) => LayerEffect(
    id: id,
    kind: EffectKind.spherize,
    parameters: {'sphereRadius': EffectParameter(value: radius)},
  );

  testWidgets('🎯a length is carried by its mark, on the header of its effect '
      'and on its own lane: where the folder shows it, a whole pixel at a '
      'time, one undo', (tester) async {
    final s = sessionOf(spherized(100), null);
    await pumpArea(tester, s);
    for (final lane in [null, 'sphereRadius']) {
      s.standOnRow(
        LaneRowAddress(
          row,
          lane == null ? effectGroupLaneId(id) : effectLaneId(id, lane),
        ),
      );
      await tester.pump();
      final before = effectOf(s);
      final mark = box(tester).marks.single;
      expect(mark.shape, HandleMarkShape.square);
      expect(mark.at.x, closeTo(centre.x + 200, 1e-6));
      expect(mark.at.y, closeTo(centre.y, 1e-6));
      expect(box(tester).crosses, hasLength(lane == null ? 1 : 0));

      await carry(
        tester,
        0,
        const [Offset(10, 0), Offset(20.3, 40)],
        held: () => expect(
          box(tester).marks.single.at.x,
          closeTo(centre.x + 260, 1e-6),
          reason: 'it goes with the hand, along its own way',
        ),
      );
      expect(valueOf(s, 'sphereRadius'), 130);
      s.undo();
      await tester.pump();
      expect(effectOf(s), before, reason: 'one undo');
    }
    await wrapUp(tester);
  });

  testWidgets('🚨an arm carries its angle and its length at once, in one '
      'undo — and a hand that goes round and round goes on turning it', (
    tester,
  ) async {
    final effect = LayerEffect(
      id: id,
      kind: EffectKind.dropShadow,
      parameters: {
        'shadowDirection': EffectParameter(value: 90),
        'shadowDistance': EffectParameter(value: 100),
      },
    );
    final s = sessionOf(effect, null);
    await pumpArea(tester, s);
    expect(box(tester).marks.first.shape, HandleMarkShape.disc);

    // From straight right of the middle to straight under it, twice as far.
    await carry(tester, 0, const [Offset(-50, 100), Offset(-50, 100)]);
    expect(valueOf(s, 'shadowDirection'), closeTo(180, 0.05));
    expect(valueOf(s, 'shadowDistance'), 200);
    s.undo();
    await tester.pump();
    expect(effectOf(s), effect, reason: 'one undo for the two');

    // Round by quarters: down, left, up, right, and down again.
    await carry(tester, 0, const [
      Offset(-100, 100),
      Offset(-100, -100),
      Offset(100, -100),
      Offset(100, 100),
      Offset(-100, 100),
    ]);
    expect(valueOf(s, 'shadowDirection'), closeTo(90 + 360 + 90, 0.05));
    expect(valueOf(s, 'shadowDistance'), 100);
    await wrapUp(tester);
  });

  testWidgets('a value\'s lane shows the marks that carry it and no other', (
    tester,
  ) async {
    final s = sessionOf(
      LayerEffect(id: id, kind: EffectKind.dropShadow),
      'shadowSoftness',
    );
    await pumpArea(tester, s);
    expect(
      [for (final mark in box(tester).marks) mark.shape],
      [HandleMarkShape.diamond],
    );
    for (final lane in ['shadowDirection', 'shadowDistance']) {
      s.standOnRow(LaneRowAddress(row, effectLaneId(id, lane)));
      await tester.pump();
      expect(
        [for (final mark in box(tester).marks) mark.shape],
        [HandleMarkShape.disc],
        reason: lane,
      );
    }
    s.standOnRow(LaneRowAddress(row, effectGroupLaneId(id)));
    await tester.pump();
    expect(
      [for (final mark in box(tester).marks) mark.shape],
      [HandleMarkShape.disc, HandleMarkShape.diamond, HandleMarkShape.strip],
    );
    expect(find.byType(ColorSwatchButton), findsOneWidget);
    s.standOnRow(LaneRowAddress(row, effectLaneId(id, 'shadowColor')));
    await tester.pump();
    expect(box(tester).marks, isEmpty);
    expect(find.byType(ColorSwatchButton), findsOneWidget);
    await wrapUp(tester);
  });

  testWidgets('🎯a share is carried along its strip at the picture\'s foot: '
      'all of its range in the strip\'s length, one undo', (tester) async {
    final effect = LayerEffect(
      id: id,
      kind: EffectKind.noise,
      parameters: {'noiseAmount': EffectParameter(value: 20)},
    );
    final s = sessionOf(effect, null);
    await pumpArea(tester, s);
    await tester.pumpAndSettle();
    final mark = box(tester).marks.single;
    expect((mark.shape, mark.share), (HandleMarkShape.strip, 0.2));
    final view = tester.getRect(find.byType(RowTransformBox));
    final page = box(tester).viewport.canvasToViewportOffset(
      CanvasPoint(x: centre.x, y: 2 * centre.y),
    );
    final at = markOnScreen(tester, 0) - view.topLeft;
    expect(at.dx, closeTo(page.dx, 1e-6), reason: 'under its middle');
    expect(at.dy, greaterThan(page.dy - 1), reason: 'and not on it');
    expect(at.dy, lessThanOrEqualTo(view.height - 14));

    final hand = await tester.startGesture(
      markOnScreen(tester, 0),
      kind: PointerDeviceKind.mouse,
    );
    await hand.moveBy(const Offset(10, 6));
    await tester.pump();
    await hand.moveBy(const Offset(13, -30));
    await tester.pump();
    expect(box(tester).marks.single.share, closeTo(0.7, 1e-9));
    expect(markOnScreen(tester, 0) - view.topLeft, at, reason: 'it stays');
    await hand.up();
    await tester.pump();
    expect(valueOf(s, 'noiseAmount'), 70);
    s.undo();
    await tester.pump();
    expect(effectOf(s), effect, reason: 'one undo');
    await wrapUp(tester);
  });

  testWidgets('🎯a colour is the app\'s own colour button, and what is turned '
      'in its window is written once, as it closes', (tester) async {
    // Of its own two colours, which are read at no other word.
    final effect = LayerEffect(
      id: id,
      kind: EffectKind.glow,
      parameters: {'glowColors': EffectParameter(value: 1)},
    );
    final s = sessionOf(effect, null);
    await pumpArea(tester, s);
    expect(find.byType(ColorSwatchButton), findsNWidgets(2));

    await tester.tap(find.byType(ColorSwatchButton).last);
    await tester.pumpAndSettle();
    final wheel = find.byKey(const ValueKey<String>('color-picker-wheel'));
    final at = tester.getRect(wheel);
    final hand = await tester.startGesture(
      at.center,
      kind: PointerDeviceKind.mouse,
    );
    await hand.moveBy(const Offset(18, -18));
    await tester.pump();
    await hand.moveBy(const Offset(8, 4));
    await tester.pump();
    await hand.up();
    await tester.pumpAndSettle();
    expect(effectOf(s), effect, reason: 'shown and not written');
    final shown = tester
        .widget<ColorSwatchButton>(find.byType(ColorSwatchButton).last)
        .color;
    expect(shown, isNot(effect.specOf('glowColorB')!.defaultValue.toInt()));

    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(wheel, findsNothing);
    expect(effectOf(s).colors['glowColorB']!.keyAt(0)!.value, shown);
    expect(effectOf(s).colors['glowColorA']!.keys, isEmpty);
    s.undo();
    await tester.pump();
    expect(effectOf(s), effect, reason: 'one undo');
    await wrapUp(tester);
  });

  testWidgets('🚨a colour to take goes with the hand over the picture, holds '
      'what it is on, and is back at its foot once let go', (tester) async {
    const left = 0xFFC8280A;
    const right = 0xFF323C46;
    final effect = LayerEffect.defaults(id: id, kind: EffectKind.colorKey);
    final s = sessionOf(effect, 'keyColor');
    await pumpArea(tester, s);
    _ink(s, row, cel, left: left, right: right);
    await tester.pumpAndSettle();
    final mark = box(tester).marks.single;
    expect(mark.shape, HandleMarkShape.pick);
    final foot = markOnScreen(tester, 0);
    final origin = tester.getTopLeft(find.byType(RowTransformBox));
    Offset onScreen(double dx) =>
        origin +
        box(tester).viewport.canvasToViewportOffset(
          CanvasPoint(x: centre.x + dx, y: centre.y),
        );

    final hand = await tester.startGesture(foot, kind: PointerDeviceKind.mouse);
    await hand.moveBy(const Offset(0, -20));
    await tester.pump();
    await hand.moveTo(onScreen(-100));
    await tester.pump();
    expect(box(tester).marks.single.colour, const Color(left));
    // ⛔Read off the picture as it was pressed: what is taken there has
    // changed the one shown.
    await hand.moveTo(onScreen(-90));
    await tester.pump();
    expect(box(tester).marks.single.colour, const Color(left));
    await hand.moveTo(onScreen(100));
    await tester.pump();
    expect(box(tester).marks.single.colour, const Color(right));
    expect(effectOf(s), effect, reason: 'shown and not written');
    await hand.up();
    await tester.pump();
    expect(effectOf(s).colors['keyColor']!.keyAt(0)!.value, right);
    expect(markOnScreen(tester, 0), foot);
    s.undo();
    await tester.pump();
    expect(effectOf(s), effect, reason: 'one undo');

    // It is under the hand all the way, and back at the foot for the next.
    PaintPattern drawnUnder(Offset at) => paints
      ..something(
        (method, arguments) =>
            method == #drawCircle &&
            ((arguments[0] as Offset) - (at - origin)).distance < 0.01,
      );
    final painted = find.descendant(
      of: find.byKey(const ValueKey<String>('row-transform-box')),
      matching: find.byType(CustomPaint),
    );
    final again = await tester.startGesture(
      foot,
      kind: PointerDeviceKind.mouse,
    );
    await again.moveTo(onScreen(-60));
    await tester.pump();
    expect(painted, drawnUnder(onScreen(-60)));
    await again.moveTo(onScreen(-100));
    await tester.pump();
    expect(painted, drawnUnder(onScreen(-100)));
    expect(painted, isNot(drawnUnder(foot)));
    await again.up();
    await tester.pump();
    expect(painted, drawnUnder(foot));
    expect(painted, isNot(drawnUnder(onScreen(-100))));
    await wrapUp(tester);
  });

  testWidgets('🚨a length of nothing still shows its mark, beside the cross '
      'it stands on, and the hand takes it there', (tester) async {
    final s = sessionOf(spherized(0), null);
    await pumpArea(tester, s);
    final mark = box(tester).marks.single;
    expect(mark.at, box(tester).crosses.single.at, reason: '⛔premise');
    expect(mark.aside.dx, greaterThan(handleGrabSide / 2));
    expect(mark.aside.dy, closeTo(0, 1e-9), reason: 'along its own way');

    // From where it is drawn, by as far as the hand goes and no further.
    await carry(tester, 0, const [Offset(25, 0), Offset(25, 0)]);
    expect(valueOf(s, 'sphereRadius'), 50);

    // Across what it stands on, it is the least it may be.
    await carry(tester, 0, const [Offset(-60, 0), Offset(-60, 0)]);
    expect(valueOf(s, 'sphereRadius'), 0);
    await wrapUp(tester);
  });

  testWidgets('no mark: of an effect switched off, of one whose values are '
      'of no place, and of a value no mark carries', (tester) async {
    final s = sessionOf(spherized(100), null);
    await pumpArea(tester, s);
    expect(find.byType(RowTransformBox), findsOneWidget);
    s.laneVerbs.toggleLaneEffectEnabled(row, id, description: 'Effect off');
    await tester.pump();
    expect(find.byType(RowTransformBox), findsNothing);
    await wrapUp(tester);

    final graded = sessionOf(
      LayerEffect(id: id, kind: EffectKind.brightnessContrast),
      null,
    );
    await pumpArea(tester, graded);
    expect(find.byType(RowTransformBox), findsNothing);
    await wrapUp(tester);
  });

  testWidgets('🎯a plugin\'s marks are carried as the app\'s own are', (
    tester,
  ) async {
    final s = sessionOf(
      LayerEffect(
        id: id,
        kind: EffectKind.plugin,
        plugin: fxPluginDescriptionOf(
          'test.marks',
          params: const [
            {'id': 'p', 'kind': 'point', 'label': 'P'},
            {
              'id': 'r',
              'kind': 'number',
              'label': 'R',
              'min': 0,
              'max': 500,
              'default': 100,
              'handle': 'size',
            },
          ],
        ),
      ),
      null,
    );
    await pumpArea(tester, s);
    expect(box(tester).crosses, hasLength(1));
    expect(box(tester).marks.single.shape, HandleMarkShape.square);
    await carry(tester, 0, const [Offset(30, 0), Offset(20, 0)]);
    expect(valueOf(s, 'r'), 150);
    await wrapUp(tester);
  });
}
