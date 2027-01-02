import 'package:collection/collection.dart' show IterableExtension;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart'
    show trackTransformLaneCarrierId;
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_playhead_mapping.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart';

import '../../helpers/a_move_lands.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/panel_sill.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/surface_rgba_in_place.dart';
import '../../helpers/test_window.dart';
import '../../helpers/the_layer_panel.dart';

typedef _Hand = Future<void> Function(WidgetTester, EditorSessionManager);

/// 🗣️유저 2027-01-02: 「서있는곳 옮기는거 막을지는 tvp확인해서
/// 그거대로 통일해줘」. TVPaint (11.7.5, by 검증) drops every key pressed under a
/// stroke: the line goes on whole where it began, and nothing pressed works
/// by itself once the pen is up.
///
/// So every hand that would move where the user stands — the row, the frame,
/// the cut, the layer inside the cel — moves nothing under the pen, takes
/// none of the line and does nothing afterwards; the same hand, the pen up,
/// moves it. An edit's button is another matter: it cuts the line and works
/// at once (only_a_stroke_holds_the_playhead_test.dart).
void main() {
  const cutId = CutId('cut');
  const nextCut = CutId('next');
  const top = LayerId('top');
  const row = LayerId('row');
  const foot = LayerId('foot');
  const trackId = TrackId('track');
  const storyboard = WorkingPanel.storyboard;

  setUp(() => AppInput.settings.value = const AppInputSettings());
  tearDown(() => AppInput.settings.value = const AppInputSettings());

  Layer rowOf(String cut, LayerId id) => Layer(
    id: id,
    name: id.value,
    frames: [
      for (var at = 0; at < 3; at += 1)
        Frame(
          id: FrameId('$cut-${id.value}-$at'),
          duration: 1,
          layers: CelLayers(
            nodes: const [
              CelLayer(number: 1, name: 'one'),
              CelLayer(number: 2, name: 'two'),
              CelLayer(number: 3, name: 'three'),
            ],
          ),
        ),
    ],
    timeline: {
      for (var at = 0; at < 3; at += 1)
        at: TimelineExposure.drawing(
          FrameId('$cut-${id.value}-$at'),
          length: 1,
        ),
    },
  );

  Cut cutOf(CutId id, List<LayerId> rows) => Cut(
    id: id,
    name: id.value,
    duration: 6,
    // Small: a picture is made of it at every move.
    canvasSize: const CanvasSize(width: 320, height: 180),
    layers: [
      for (final row in rows) rowOf(id.value, row),
      Layer(
        id: LayerId('${id.value}-conte'),
        name: 'conte',
        kind: LayerKind.storyboard,
        frames: const [],
      ),
    ],
  );

  final project = Project(
    id: const ProjectId('project'),
    name: 'Under the pen',
    createdAt: DateTime.utc(2027),
    tracks: [
      Track(
        id: trackId,
        name: 'Video',
        cuts: [
          cutOf(cutId, [foot, row, top]),
          cutOf(nextCut, const [LayerId('there')]),
        ],
      ),
    ],
  );

  /// Everything a user stands on.
  Object standOf(EditorSessionManager s) {
    final cel = s.activeCutOrNull?.layers
        .where((layer) => layer.id == s.activeLayerId)
        .firstOrNull
        ?.frames
        .elementAtOrNull(s.currentFrameIndex);
    return (
      cut: s.activeCutOrNull?.id,
      frame: s.currentFrameIndex,
      layer: s.activeLayerId,
      inside: cel == null
          ? null
          : s.standingCelLayers.numberIn(s.activeLayerId!, cel),
      timeline: s.standing.timelineStandingRow,
      storyboard: s.standing.storyboardStandingRow,
    );
  }

  Future<void> pumpFrames(WidgetTester tester, [int frames = 12]) async {
    for (var i = 0; i < frames; i += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// Stands in the middle of everything, in the timeline: each hand has
  /// somewhere to go on either side.
  Future<void> standInTheMiddle(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    session.rowSelection.value = const [];
    session.goToCut(cutId, 1);
    await theMoveLands(tester, session);
    session.standOnRow(const TrackRowAddress(trackId), panel: storyboard);
    await theMoveLands(tester, session);
    session.standOnRow(const LayerRowAddress(row));
    await theMoveLands(tester, session);
    session.selectFrameIndex(1);
    await theMoveLands(tester, session);
    session.celLayers.standOn(row, const FrameId('cut-row-1'), 2);
    await pumpFrames(tester);
  }

  Future<EditorSessionManager> pumpApp(WidgetTester tester) async {
    openTestWindow(tester, const Size(1700, 1000));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: project)),
    );
    await tester.pumpAndSettle();
    await openTheLayerPanel(tester);
    // Rows alone: a picture of theirs is laid in real time, which nothing
    // here waits for, and one on its way stays past the test.
    await pickPanelSetting(tester, 'layers', 'layers-pictures-none');
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    await standInTheMiddle(tester, session);
    return session;
  }

  int inkOf(EditorSessionManager session) {
    final surface = session.pixelEditing.coordinator!.currentSurfaceOf(
      BrushFrameKey(
        projectId: const ProjectId('project'),
        trackId: trackId,
        cutId: cutId,
        layerId: row,
        pictureId: PictureId.at(const FrameId('cut-row-1'), 2),
      ),
    );
    var ink = 0;
    for (var y = 0; y < surface.canvasSize.height; y += 1) {
      for (var x = 0; x < surface.canvasSize.width; x += 1) {
        if ((surfaceRgbaInPlace(surface, x, y) ?? 0) != 0) {
          ink += 1;
        }
      }
    }
    return ink;
  }

  Future<void> tap(WidgetTester tester, Offset at) =>
      tester.tapAt(at, kind: PointerDeviceKind.touch);

  /// Taps [shown], brought into view: what stood before may have scrolled it
  /// out.
  Future<void> tapOnIt(WidgetTester tester, Finder shown) async {
    await tester.ensureVisible(shown);
    await tester.pump();
    await tap(tester, tester.getCenter(shown));
  }

  Future<void> tapOn(WidgetTester tester, String name) =>
      tapOnIt(tester, find.named(name).first);

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    LogicalKeyboardKey? held,
  }) async {
    if (held != null) {
      await tester.sendKeyDownEvent(held);
    }
    await tester.sendKeyEvent(key);
    if (held != null) {
      await tester.sendKeyUpEvent(held);
    }
  }

  const control = LogicalKeyboardKey.controlLeft;
  const shift = LogicalKeyboardKey.shiftLeft;

  final lane = LaneRowAddress(row, transformGroupHeaderLane.laneId);

  final hands = <String, _Hand>{
    for (final (named, key) in const [
      ('←', LogicalKeyboardKey.arrowLeft),
      ('→', LogicalKeyboardKey.arrowRight),
      ('↑', LogicalKeyboardKey.arrowUp),
      ('↓', LogicalKeyboardKey.arrowDown),
    ]) ...{
      named: (tester, _) => press(tester, key),
      // A block on, or a layer inside the cel (Clip Studio's keys).
      if (named == '←' || named == '→')
        'Ctrl+$named': (tester, _) => press(tester, key, held: control)
      else
        'Shift+$named': (tester, _) => press(tester, key, held: shift),
    },
    'a row\'s name': (tester, _) => tapOn(tester, 'timeline-layer-name-foot'),
    'a row\'s cell': (tester, _) => tap(
      tester,
      tester.getTopLeft(find.named('timeline-row-cells-foot')) +
          const Offset(150, 8),
    ),
    'the ruler': (tester, _) => tap(
      tester,
      Offset(
        tester.getTopLeft(find.named('timeline-row-cells-foot')).dx + 150,
        tester
            .getCenter(
              find.byKey(const ValueKey('timeline-ruler-playhead-writing')),
            )
            .dy,
      ),
    ),
    // By their names: a button of the row ends the line and does its work.
    'a layer inside the cel, on the layer panel': (tester, _) => tapOnIt(
      tester,
      find.descendant(
        of: find.named('layers-cel-row-row-cut-row-1-0'),
        matching: find.text('one'),
      ),
    ),
    'a row on the layer panel': (tester, _) =>
        tapOn(tester, 'layers-layer-name-foot'),
    'a cut picked': (_, session) async => session.selectCut(nextCut),
    'a frame of another cut gone to': (_, session) async =>
        session.goToCut(nextCut, 2),
    'a frame of the track\'s': (_, session) async =>
        session.selectGlobalFrame(8),
    'the track\'s start': (_, session) async =>
        seekStoryboardPlayheadToTrackStart(session),
    for (final (named, onto) in <(String, TimelineRowAddress)>[
      ('the cut\'s row', const TrackRowAddress(trackId)),
      ('the conte\'s row', LayerRowAddress(trackConteRowId(trackId))),
      ('a lane', lane),
    ])
      'a cell of $named in the storyboard': (_, session) async =>
          session.standing.standInStoryboard(() {
            session.selectRow(onto);
            seekStoryboardGlobalFrame(session, 2);
          }),
    'a lane picked on the storyboard\'s rail': (_, session) async =>
        session.selectRow(
          LaneRowAddress(trackTransformLaneCarrierId(trackId), lane.laneId),
        ),
    'the conte\'s row picked on the storyboard\'s rail': (_, session) async =>
        session.selectRow(LayerRowAddress(trackConteRowId(trackId))),
    'a lane on the timeline': (_, session) async => session.standOnRow(lane),
    'a sweep over another row\'s lanes': (_, session) async =>
        session.rangeSelections.updateLaneRangeSelectionDrag(
          layerId: foot,
          laneId: lane.laneId,
          anchorIndex: 0,
          headIndex: 2,
          spanLaneIds: [lane.laneId],
        ),
  };

  Future<void> settle(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    await pumpFrames(tester);
    await theMoveLands(tester, session);
  }

  /// The last stand asked for pictures too: a lay's screen is freed once the
  /// lay ends, and the test after it.
  Future<void> theLastLayEnds(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    await theMoveLands(tester, session);
    final pictures = session.playbackRig.framePictures.store;
    expect(await settleAsync(tester, () => !pictures.debugIsLaying), isTrue);
  }

  // One app, and one line drawn with every hand tried under it: an app and a
  // line for each took the file ten minutes.
  testWidgets('🎯no hand moves the stand under the pen, nor once it is up', (
    tester,
  ) async {
    final session = await pumpApp(tester);

    /// The ink of one line, with [midway] done while its pen is down.
    Future<int> line([Future<void> Function()? midway]) async {
      final pen = await tester.startGesture(
        visibleCanvasPoint(tester),
        kind: PointerDeviceKind.stylus,
      );
      await tester.pump();
      await pen.moveBy(const Offset(24, 12));
      await tester.pump();
      expect(session.strokeInFlight, isTrue, reason: '⛔CONTROL');
      await midway?.call();
      await pen.moveBy(const Offset(24, 12));
      await tester.pump();
      await pen.up();
      await settle(tester, session);
      return inkOf(session);
    }

    // Ink where the other cut is gone to, and no picture of it there yet: a
    // move that waits for one is a move that could come after the pen.
    session.goToCut(nextCut, 2);
    await theMoveLands(tester, session);
    await line();
    await standInTheMiddle(tester, session);
    session.playbackRig.framePictures.store.letGoUnpinnedWhere((_) => true);
    session.goToCut(nextCut, 2);
    expect(
      session.standsWithItsPicture.waitsFor.value,
      isNotNull,
      reason: '⛔CONTROL',
    );
    await theMoveLands(tester, session);
    await standInTheMiddle(tester, session);
    final stood = standOf(session);
    final steps = session.historyManager.undoCount;

    final whole = await line();
    expect(whole, greaterThan(0), reason: '⛔CONTROL');
    session.undo();
    await settle(tester, session);
    expect(inkOf(session), 0, reason: '⛔CONTROL: taken back');

    session.playbackRig.framePictures.store.letGoUnpinnedWhere((_) => true);
    final drawn = await line(() async {
      for (final MapEntry(key: named, value: hand) in hands.entries) {
        await hand(tester, session);
        await pumpFrames(tester, 2);
        expect(tester.takeException(), isNull, reason: named);
        expect(standOf(session), stood, reason: '$named, under the pen');
        expect(session.strokeInFlight, isTrue, reason: '$named cut the line');
      }
    });
    expect(standOf(session), stood, reason: 'nor once the pen is up');
    expect(session.historyManager.undoCount, steps + 1);
    expect(drawn, whole, reason: 'the line, whole');
    await theLastLayEnds(tester, session);
  });

  // A few hands to a test: all of them in one outlived its ten minutes beside
  // a full line.
  for (final some in hands.entries.slices(5)) {
    testWidgets('⛔CONTROL: with the pen up, ${some.map((it) => it.key).join(
      ', ',
    )}: each moves the stand', (tester) async {
      final session = await pumpApp(tester);
      final stood = standOf(session);
      for (final MapEntry(key: named, value: hand) in some) {
        await hand(tester, session);
        await settle(tester, session);
        expect(standOf(session), isNot(stood), reason: named);
        await standInTheMiddle(tester, session);
        expect(standOf(session), stood, reason: '⛔premise after $named');
      }
      await theLastLayEnds(tester, session);
    });
  }
}
