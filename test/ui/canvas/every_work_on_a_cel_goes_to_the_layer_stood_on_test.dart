import 'dart:typed_data';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/cel_pictures.dart' show rowWithLayersHung;
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_piece.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/models/pixel_verb_settings.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/cel_layers_laid.dart' show celLayersShown;
import 'package:anicel/src/services/cel_pixel_overwrite.dart'
    show CelPixelVerb;
import 'package:anicel/src/services/cel_text_laying.dart'
    show celSurfaceWithTextsLaid;
import 'package:anicel/src/services/command.dart' show PressedStep;
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/sheet_canvas_panel.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/inner_layer_hands.dart'
    show stepInnerLayer;
import 'package:anicel/src/ui/session/pixel_clip.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_layer.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_marks.dart' show SheetPoints;
import 'package:anicel/src/ui/sheet/sheet_windows.dart';
import 'package:anicel/src/ui/text/cel_text_bake.dart' show debugCelTextBaker;

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_fill_on_the_engine.dart' show celOfPixels;
import '../../helpers/cel_text_tool_harness.dart'
    show boxFillingBake, textField, typeText;
import '../../helpers/panel_finders.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/test_window.dart';
import '../../helpers/the_tree_goes_first.dart';
import '../../helpers/wait_window.dart';

/// 🗣️유저 2026-12-31: 「이너레이어는 … 절대 버그 안나도록 최대한 다방면으로
/// 검증하고 철저하게하자」 (card inner-layers-are-proven-from-every-side, ①).
///
/// EVERY WORK THAT WRITES A CEL'S PIXELS, IN THE WHOLE APP: it writes the
/// layer stood on and no other of the cel's, one undo takes it back whole,
/// and a redo lays it again. The works are the tools of [CanvasTool], the
/// rows of [CelPixelVerb] and [PixelClipboardVerb], the nudge and the
/// stroke laid again — [_works] is asked to name every value of the three,
/// so one added is asked here too. A hand does them on the canvas, and on
/// the conte's picture of the cel as well.
void main() {
  opensTheEnginesScreens();

  test('⛔every tool, every row of the colour edit list and of its clipboard '
      'is a work here, or says why it is none', () {
    final named = {for (final work in _works) ...work.of};
    expect(
      {
        ...CanvasTool.values,
        ...CelPixelVerb.values,
        ...PixelClipboardVerb.values,
      }.difference(named).difference(_writesNoCel.keys.toSet()),
      isEmpty,
    );
  });

  for (final (cel: (:cel, :layers, :on, :synced), :conte) in [
    for (final cel in _cels) (cel: cel, conte: false),
    // A synced attach row is no conte's.
    for (final cel in _cels)
      if (!cel.synced) (cel: cel, conte: true),
  ]) {
    for (final hand in [
      PointerDeviceKind.mouse,
      PointerDeviceKind.stylus,
      PointerDeviceKind.touch,
    ]) {
      testWidgets('🎯every work writes the layer stood on alone, and is taken '
          'back and laid again: $cel, by ${hand.name} on the '
          '${conte ? 'conte' : 'canvas'}', (tester) async {
        final app = await _App.open(
          tester,
          layers,
          on: on,
          hand: hand,
          synced: synced,
          conte: conte,
        );
        final wrong = <String>[];
        // What no pointer does is the same by each: asked with the first.
        for (final work in _works.where(
          (work) =>
              (hand == PointerDeviceKind.mouse && !conte) || work.byHand,
        )) {
          final before = app.pictures();
          final steps = app.steps;
          await work.done(app);
          await app.frames();
          final after = app.pictures();
          final wrote = _moved(before, after);
          if (!_same(wrote, {on})) {
            wrong.add('${work.name}: wrote $wrote');
          }
          if (app.steps != steps + 1) {
            wrong.add('${work.name}: ${app.steps - steps} steps');
          }
          while (app.steps > steps) {
            app.session.undo();
            await app.lands();
          }
          final back = _moved(before, app.pictures());
          if (back.isNotEmpty) {
            wrong.add('${work.name}: undone, $back is not as it was');
          }
          app.session.redo();
          await app.lands();
          final again = _moved(after, app.pictures());
          if (again.isNotEmpty) {
            wrong.add('${work.name}: laid again, $again is not as it was');
          }
          app.session.undo();
          await app.lands();
          await app.letGo();
        }
        expect(wrong, isEmpty);
      });
    }
  }

  // F-761's key, pressed with the pen down (검증/메인PC 2027-01-01) — and
  // the rows' own, and a press on either by another hand.
  for (final (:by, :stands) in <({String by, void Function(_App) stands})>[
    (by: 'nothing', stands: (_) {}),
    (
      by: 'the key of the layers in the cel',
      stands: (app) => stepInnerLayer(app.session, up: false),
    ),
    (
      by: 'a press on a layer in the cel',
      stands: (app) => app.session.celLayers.standOn(app._row, app._cel, 1),
    ),
    (
      by: 'the key of the rows',
      stands: (app) => app.session.walkToRow(app.anotherRow),
    ),
    (
      by: 'a press on a row',
      stands: (app) => app.session.standOnRow(app.anotherRow),
    ),
  ]) {
    testWidgets('🚨a stroke is whole in the layer it began on, whatever would '
        'stand elsewhere under the pen: $by', (tester) async {
      final app = await _App.open(
        tester,
        CelLayers(nodes: const [CelLayer.first, CelLayer(number: 2)]),
        on: 2,
        hand: PointerDeviceKind.stylus,
      );
      final before = app.pictures();
      await app.drag(CanvasTool.brush);
      final whole = app.pictures();
      expect(_moved(before, whole), {2}, reason: '⛔premise');
      app.session.undo();
      await app.lands();

      final steps = app.steps;
      await app.drag(CanvasTool.brush, midway: () => stands(app));
      expect(_moved(whole, app.pictures()), isEmpty);
      expect(app.steps, steps + 1);
      expect(
        (
          app.session.activeLayerId,
          app.session.standingCelLayers.numberIn(
            app.session.activeLayerId!,
            app.session.selectedFrame!,
          ),
        ),
        (app._row, 2),
        reason: 'it waits for the pen, as the playhead does',
      );
      stands(app);
      await app.lands();
      expect(
        (
          app.session.activeLayerId,
          app.session.standingCelLayers.numberIn(
            app._row,
            app.session.layerById(app._row)!.frames.single,
          ),
        ),
        by == 'nothing' ? (app._row, 2) : isNot((app._row, 2)),
        reason: '⛔premise: with the pen up it stands there',
      );
    });
  }

  // ↩️The selection's pill cut a layer whose eye was shut (검증/서피스
  // 2026-12-31).
  for (final (cel: (:cel, :layers, :on), :conte) in [
    for (final cel in _shut)
      for (final conte in [false, true]) (cel: cel, conte: conte),
  ]) {
    testWidgets('🚨no work writes a layer that does not show, nor any other '
        'in its place: $cel, on the ${conte ? 'conte' : 'canvas'}', (
      tester,
    ) async {
      final app = await _App.open(
        tester,
        layers,
        on: on,
        hand: PointerDeviceKind.mouse,
        conte: conte,
      );
      final wrong = <String>[];
      final (before, steps) = (app.pictures(), app.steps);
      for (final work in _works.where((work) => !conte || work.byHand)) {
        await work.done(app);
        await app.letGo();
        if (_moved(before, app.pictures()) case final wrote
            when wrote.isNotEmpty) {
          wrong.add('${work.name}: wrote $wrote');
        }
        if (app.steps != steps) {
          wrong.add('${work.name}: ${app.steps - steps} steps');
        }
        while (app.steps > steps) {
          app.session.undo();
          await app.lands();
        }
      }
      expect(wrong, isEmpty);
    });
  }
}

/// The cels nothing may be written in: the one stood on does not show.
final List<({String cel, CelLayers layers, int on})> _shut = [
  (
    cel: 'its own eye shut',
    layers: CelLayers(
      nodes: [
        CelLayer.first,
        CelLayer(number: 2, laying: laidPlain.withEye(isVisible: false)),
      ],
    ),
    on: 2,
  ),
  (
    cel: 'its folder\'s eye shut',
    layers: CelLayers(
      nodes: [
        CelLayer.first,
        CelFolder(
          name: 'folder',
          laying: laidPlain.withEye(isVisible: false),
          nodes: const [CelLayer(number: 2)],
        ),
      ],
    ),
    on: 2,
  ),
];

const _drawn = (row: LayerId('row'), cel: FrameId('cel'));
const _paper = CanvasSize(width: 640, height: 360);

/// The cels the works are done in: how their layers lie, and the one stood
/// on.
final List<({String cel, CelLayers layers, int on, bool synced})> _cels = [
  (
    cel: 'a cel of one layer',
    layers: CelLayers.plain,
    on: 1,
    synced: false,
  ),
  (
    cel: 'two layers in the cel of a synced attach row',
    layers: CelLayers(
      nodes: const [CelLayer.first, CelLayer(number: 2)],
    ),
    on: 1,
    synced: true,
  ),
  (
    cel: 'two layers, on the lower',
    layers: CelLayers(
      nodes: const [CelLayer.first, CelLayer(number: 2)],
    ),
    on: 1,
    synced: false,
  ),
  (
    cel: 'three layers, on the middle one, laid over the others at half',
    layers: CelLayers(
      nodes: [
        CelLayer.first,
        CelLayer(number: 2, laying: laidPlain.withOpacity(0.5)),
        const CelLayer(number: 3),
      ],
    ),
    on: 2,
    synced: false,
  ),
  (
    cel: 'on one in a folder',
    layers: CelLayers(
      nodes: [
        CelLayer.first,
        CelFolder(
          name: 'folder',
          nodes: const [CelLayer(number: 2), CelLayer(number: 3)],
        ),
        const CelLayer(number: 4),
      ],
    ),
    on: 2,
    synced: false,
  ),
  (
    cel: 'on one clipping to the layer under it, another shut',
    layers: CelLayers(
      nodes: [
        CelLayer.first,
        CelLayer(number: 2, laying: laidPlain.withClip(clips: true)),
        CelLayer(number: 3, laying: laidPlain.withEye(isVisible: false)),
      ],
    ),
    on: 2,
    synced: false,
  ),
];

/// What writes no cel, and why it is no work here.
const _writesNoCel = <Enum, String>{
  CanvasTool.eyedropper: 'it only reads',
  CanvasTool.select: 'it marks what the others work in',
  CanvasTool.guide: 'it writes the cut\'s guides',
  PixelClipboardVerb.copy: 'it only reads',
  CanvasTool.cut: 'it takes a piece in the hand',
  CanvasTool.cutWhole: 'it takes a piece in the hand',
};

typedef _Work = ({
  String name,
  Set<Enum> of,
  bool byHand,
  Future<void> Function(_App app) done,
});

final List<_Work> _works = [
  for (final tool in [
    CanvasTool.brush,
    CanvasTool.eraser,
    CanvasTool.shape,
    CanvasTool.fillShape,
  ])
    (name: tool.name, of: {tool}, byHand: true, done: (app) => app.drag(tool)),
  (
    name: 'fill',
    of: {CanvasTool.fill},
    byHand: true,
    done: (app) async {
      final steps = app.steps;
      final shows = app.standsWhereItShows;
      await app.tap(CanvasTool.fill);
      // What a fill floods is found on a real clock — nothing, where the
      // layer stood on does not show.
      const step = Duration(milliseconds: 16);
      if (shows) {
        await settleAsync(app.tester, () => app.steps > steps, step: step);
      } else {
        await lendBothClocks(app.tester, rounds: 100, step: step);
      }
      await app.lands();
    },
  ),
  (
    name: 'stamp',
    of: {CanvasTool.cutStamp},
    byHand: true,
    done: (app) async {
      await app.hold(CanvasTool.cutStamp);
      app.session.pixelVerbs.cutToolHand!(_redPiece);
      await app.frames();
      await app.tap(CanvasTool.cutStamp);
    },
  ),
  (
    name: 'transform',
    of: {CanvasTool.move},
    byHand: true,
    done: (app) async {
      await app.drag(CanvasTool.move);
      await app.enter();
    },
  ),
  (
    name: 'the last stroke laid again',
    of: {CanvasTool.brush},
    byHand: false,
    done: (app) async {
      await app.drag(CanvasTool.brush);
      app.session.undo();
      await app.lands();
      await app.enter();
    },
  ),
  for (final verb in CelPixelVerb.values)
    (
      name: verb.name,
      of: {verb},
      byHand: false,
      done: (app) async {
        await app.hold(CanvasTool.brush);
        await app.step(app.session.pixelVerbs.pixelVerbStep(verb));
      },
    ),
  (
    name: 'a verb in a selection',
    of: {CelPixelVerb.clearPixels, CanvasTool.select},
    byHand: false,
    done: (app) async {
      await app.select();
      await app.step(
        app.session.pixelVerbs.pixelVerbStep(CelPixelVerb.clearPixels),
      );
    },
  ),
  (
    name: 'pixels cut',
    of: {PixelClipboardVerb.cut},
    byHand: false,
    done: (app) => app.step(
      app.session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.cut),
    ),
  ),
  for (final verb in [
    PixelClipboardVerb.pasteAbove,
    PixelClipboardVerb.pasteBelow,
  ])
    (
      name: verb.name,
      of: {verb},
      byHand: false,
      done: (app) async {
        // Read off the cel, and laid back a step aside of it.
        app.session.appClipboard.pixels.hold(
          PixelClip.one(_redPiece),
          forOthers: _redPiece,
          of: const [],
        );
        await app.step(app.session.pixelVerbs.pixelClipboardVerbStep(verb));
      },
    ),
  (
    name: 'a nudge',
    of: const {},
    byHand: false,
    done: (app) async {
      await app.select();
      await app.step(app.session.pixelVerbs.nudgeStep(dx: 3, dy: 2));
    },
  ),
  (
    name: 'a nudge with nothing selected',
    of: const {},
    byHand: false,
    done: (app) async {
      await app.hold(CanvasTool.brush);
      await app.step(app.session.pixelVerbs.nudgeStep(dx: 3, dy: 2));
    },
  ),
  (
    name: 'text',
    of: {CanvasTool.text},
    byHand: true,
    done: (app) async {
      await app.tap(CanvasTool.text);
      // None is begun where the layer stood on does not show.
      if (textField().evaluate().isEmpty) {
        return;
      }
      await typeText(app.tester, 'Ab');
      // A press away lands it — in the conte's panel, the narrower, above
      // what is typed.
      await app.tap(
        CanvasTool.text,
        aside: app.conte ? const Offset(-40, -90) : const Offset(150, 90),
      );
    },
  ),
];

/// A red piece over the ink's edge.
final _redPiece = CutPiece(
  image: BrushStampImage(
    id: 'held',
    width: 20,
    height: 20,
    rgba: Uint8List.fromList([
      for (var i = 0; i < 20 * 20; i += 1) ...const [255, 0, 0, 255],
    ]),
  ),
  originLeft: _inkLeft - 10,
  originTop: _inkTop - 10,
);

const _inkLeft = 290;
const _inkTop = 150;
const _inkSide = 60;

/// The colour of layer [number]'s own.
int _colourOf(int number) => 0xFF005A14 | (40 * number) << 16;

/// What layer [number] holds: its own colour, a colour of the hand's, and
/// its own again half through — a third each, over the same place as every
/// other layer's.
BitmapSurface _inkOf(int number) => celOfPixels(_paper, {
  for (var y = 0; y < _inkSide; y += 1)
    for (var x = 0; x < _inkSide; x += 1)
      (_inkLeft + x, _inkTop + y): switch (y ~/ (_inkSide ~/ 3)) {
        0 => [40 * number, 90, 20, 255],
        1 => [0x33, 0x66, 0xCC, 255],
        _ => [40 * number, 90, 20, 100],
      },
});

typedef _Pictures = Map<int, Map<Object, List<int>>>;

/// The layers whose picture is another in [after].
Set<int> _moved(_Pictures before, _Pictures after) => {
  for (final MapEntry(key: number, value: was) in before.entries)
    if (!_alike(was, after[number]!)) number,
};

bool _alike(Map<Object, List<int>> a, Map<Object, List<int>> b) =>
    a.length == b.length &&
    a.entries.every((entry) => _equal(entry.value, b[entry.key]));

bool _equal(List<int> a, List<int>? b) {
  if (b == null || a.length != b.length) {
    return false;
  }
  for (var at = 0; at < a.length; at += 1) {
    if (a[at] != b[at]) {
      return false;
    }
  }
  return true;
}

bool _same(Set<int> a, Set<int> b) =>
    a.length == b.length && a.containsAll(b);

/// The app standing on the cel, the works' hand in it.
class _App {
  _App._(this.tester, this.hand, {required this.conte});

  final WidgetTester tester;
  final PointerDeviceKind hand;

  /// Whether the works are done on the conte's picture of the cel.
  final bool conte;

  /// The row the works are done on, and its cel.
  LayerId _row = _drawn.row;
  FrameId _cel = _drawn.cel;

  EditorWorkspace get workspace =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace));
  EditorSessionManager get session => workspace.session;
  int get steps => session.historyManager.undoCount;

  static Future<_App> open(
    WidgetTester tester,
    CelLayers layers, {
    required int on,
    required PointerDeviceKind hand,
    bool synced = false,
    bool conte = false,
  }) async {
    // One of the screen's pixels a pixel of the paper's: the canvas counts
    // its view in the device's.
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    openTestWindow(tester, const Size(1700, 900));
    theTreesScreensGo(tester);
    // A text's letters are drawn by an engine that answers in no test's
    // time: a plate as big stands in for them.
    debugCelTextBaker = boxFillingBake;
    addTearDown(() => debugCelTextBaker = null);
    if (hand == PointerDeviceKind.touch) {
      AppInput.settings.value = AppInputSettings.testCorpusBaseline.copyWith(
        touchDragOneFinger: CanvasTouchDragAction.draw,
      );
      addTearDown(
        () => AppInput.settings.value = AppInputSettings.testCorpusBaseline,
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          initialProject: _project(
            layers,
            conte ? LayerKind.storyboard : LayerKind.animation,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final app = _App._(tester, hand, conte: conte);
    final session = app.session;
    app._bringTheInkUp();
    session.selectLayer(_drawn.row);
    if (synced) {
      session.folders.addAttachedLayer(AttachedPlacement.above);
      final row = session.activeLayer!;
      app
        .._row = row.id
        .._cel = row.frames.single.id;
      session.repository.updateLayer(
        layerId: row.id,
        update: (row) => rowWithLayersHung(row, {app._cel: layers}),
      );
    }
    session.selectFrameIndex(0);
    await tester.pumpAndSettle();
    final coordinator = session.pixelEditing.coordinator!;
    for (final layer in layers.layers) {
      coordinator.restoreSurfaceSnapshot(
        session.brushFrameKeyForCut(
          session.requireActiveCut,
          app._row,
          PictureId.at(app._cel, layer.number),
        ),
        _inkOf(layer.number),
      );
    }
    session.celLayers.standOn(app._row, app._cel, on);
    // The colour a verb looks for is the layer's own, the one it lays the
    // hand's.
    final settings = PixelVerbSettings.settings;
    final was = settings.value;
    addTearDown(() => settings.value = was);
    settings.value = was.copyWith(targetColour: _colourOf(on));
    final brush = app.workspace.brushTool!;
    brush.value = brush.value.copyWith(
      color: 0xFF3366CC,
      cutSource: CanvasReadSource.layer,
    );
    await tester.pumpAndSettle();
    // Stood on where it does not show, the canvas holds no cel at all.
    expect(
      (
        session.standingCelLayers.numberIn(
          session.activeLayerId!,
          session.selectedFrame!,
        ),
        coordinator.activeFrameKey.pictureId == PictureId.at(app._cel, on),
      ),
      (on, celLayersShown(layers).contains(on)),
      reason: '⛔premise',
    );
    if (conte) {
      await app._openTheConte();
    }
    return app;
  }

  /// A row besides the one drawn on.
  LayerRowAddress get anotherRow => LayerRowAddress(
    session.layers.firstWhere((layer) => layer.id != _row).id,
  );

  /// Every layer's picture, by the tiles that hold ink, its texts laid.
  _Pictures pictures() => {
    for (final layer in _layers.layers)
      layer.number: {
        for (final MapEntry(key: at, value: tile)
            in celSurfaceWithTextsLaid(
              session.pixelEditing.coordinator!.currentSurfaceOf(
                session.brushFrameKeyForCut(
                  session.requireActiveCut,
                  _row,
                  PictureId.at(_cel, layer.number),
                ),
              ),
            ).tiles.entries)
          if (tile.pixels.any((byte) => byte != 0)) at: tile.pixels,
      },
  };

  /// Whether the layer stood on shows.
  bool get standsWhereItShows => celLayersShown(_layers).contains(
    session.standingCelLayers.numberIn(
      session.activeLayerId!,
      session.selectedFrame!,
    ),
  );

  CelLayers get _layers =>
      session.layerById(_row)!.frames.single.layers;

  Future<void> frames() async {
    for (var i = 0; i < 6; i += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// What was pressed, landed.
  Future<void> lands() async {
    await frames();
    await theStepUnderWayLands(tester);
    await waitOutTheWaitWindow(tester);
    await frames();
  }

  Future<void> hold(CanvasTool tool) async {
    final brush = workspace.brushTool!;
    brush.value = brush.value.copyWith(tool: tool);
    await frames();
  }

  /// A point of the ink — its middle, [offset] aside.
  Offset _ink([Offset offset = Offset.zero]) {
    final CanvasViewport(:panX, :panY) = session.canvasViewport.value!;
    final at = conte
        ? tester.getTopLeft(_sheet) + _onTheConte(inkMiddle + offset)
        : tester.getTopLeft(mainCanvasPanelShell()) +
              Offset(panX, panY) +
              inkMiddle +
              offset;
    final shown = conte
        ? tester.getRect(_sheet)
        : visibleCanvasRect(tester);
    expect(
      shown.contains(at),
      isTrue,
      reason: '⛔premise: no panel lies on $at, of $shown',
    );
    return at;
  }

  /// The paper at 100%, the ink's middle in the middle of what no panel
  /// lies on.
  void _bringTheInkUp() {
    final middle =
        visibleCanvasRect(tester).center -
        tester.getTopLeft(mainCanvasPanelShell()) -
        inkMiddle;
    session.canvasViewport.value = CanvasViewport(
      panX: middle.dx.roundToDouble(),
      panY: middle.dy.roundToDouble(),
    );
  }

  static final _conte = find.byType(ConteTabHost);

  /// The conte's ink, and what its panel shows of it.
  static final _sheet = find.descendant(
    of: _conte,
    matching: find.byType(SheetInkLayer),
  );

  /// [at], a pixel of the cel, on the conte's ink layer.
  Offset _onTheConte(Offset at) {
    final sheet = tester.widget<SheetInkLayer>(_sheet);
    return sheet.viewport.shownOf(
      sheet.windows.whereType<SheetPictureWindow>().singleWhere(
        (window) => window.key.pictureId.cel == _cel,
      ),
      CanvasPoint(x: at.dx, y: at.dy),
    );
  }

  /// The conte beside the canvas, its brush on: the picture of the cel at
  /// 100%, the ink all round its middle up in the panel.
  Future<void> _openTheConte() async {
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-conte-button')),
    );
    await tester.pumpAndSettle();
    final host = tester.widget<ConteTabHost>(_conte);
    host.onBrushAllowedChanged!(true);
    await tester.pumpAndSettle();
    final view = tester.widget<SheetInkLayer>(_sheet).viewport;
    final middle = _onTheConte(inkMiddle);
    final zoom =
        view.zoom *
        100 /
        (_onTheConte(inkMiddle + const Offset(100, 0)) - middle).dx;
    final paper = (middle - Offset(view.panX, view.panY)) / view.zoom;
    final pan = tester.getSize(_sheet).center(Offset.zero) - paper * zoom;
    host.viewportController!.value = CanvasViewport(
      zoom:
          zoom /
          tester
              .widget<SheetCanvasPanel>(
                find.descendant(
                  of: _conte,
                  matching: find.byType(SheetCanvasPanel),
                ),
              )
              .paperScale,
      panX: pan.dx.roundToDouble(),
      panY: pan.dy.roundToDouble(),
    );
    await tester.pumpAndSettle();
    expect(
      (_onTheConte(inkMiddle + const Offset(100, 0)) -
              _onTheConte(inkMiddle))
          .dx,
      moreOrLessEquals(100, epsilon: 0.01),
      reason: '⛔premise: at 100%',
    );
    expect(
      tester.getRect(_sheet).deflate(60).contains(_ink()),
      isTrue,
      reason: '⛔premise: the ink is up',
    );
  }

  static const inkMiddle = Offset(
    _inkLeft + _inkSide / 2,
    _inkTop + _inkSide / 2,
  );

  Future<void> drag(CanvasTool tool, {VoidCallback? midway}) async {
    await hold(tool);
    final gesture = await tester.startGesture(
      _ink(const Offset(-20, -20)),
      kind: hand,
    );
    await tester.pump();
    for (var i = 0; i < 3; i += 1) {
      await gesture.moveBy(const Offset(14, 14));
      await tester.pump();
      if (i == 1) {
        midway?.call();
        await tester.pump();
      }
    }
    await gesture.up();
    await lands();
  }

  Future<void> tap(
    CanvasTool tool, {
    Offset aside = const Offset(-40, -40),
  }) async {
    await hold(tool);
    await tester.tapAt(_ink(aside), kind: hand);
    await lands();
  }

  Future<void> select() async {
    await hold(CanvasTool.select);
    workspace.canvasSelectionCommands!.setRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape([
          for (final (x, y) in [(300, 140), (330, 140), (330, 200), (300, 200)])
            CanvasPoint(x: x.toDouble(), y: y.toDouble()),
        ]),
      ),
    );
    await frames();
  }

  Future<void> enter() async {
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await lands();
  }

  Future<void> step(PressedStep pressed) async {
    await tester.runAsync(() async => pressed.ahead?.call((_) {}));
    pressed.step();
    await lands();
  }

  /// The hand empty for the next work: no box, no selection.
  Future<void> letGo() async {
    await hold(CanvasTool.brush);
    for (final hand in workspace.selectionInHand!.all) {
      hand.setRegion(null);
    }
    await lands();
  }

  static Project _project(CelLayers layers, LayerKind kind) => Project(
    id: const ProjectId('p'),
    name: 'Works',
    createdAt: DateTime.utc(2026, 12, 31),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 'Video',
        cuts: [
          Cut(
            id: const CutId('c'),
            name: '1',
            duration: 6,
            canvasSize: _paper,
            layers: [
              Layer(id: const LayerId('under'), name: 'B', frames: const []),
              Layer(
                id: _drawn.row,
                name: 'A',
                kind: kind,
                frames: [
                  Frame(id: _drawn.cel, duration: 1, layers: layers),
                ],
                timeline: {
                  0: TimelineExposure.drawing(_drawn.cel, length: 1),
                },
              ),
            ],
          ),
        ],
      ),
    ],
  );
}
