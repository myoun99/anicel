import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_frame_range.dart'
    show TimelineFrameRangeSelection;
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline_tab_host.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/text/vertical_writing_text.dart'
    show VerticalWritingText;
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart'
    show BrushCanvasPanel;
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show railSelectedRowColor;

import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart';

/// R10 #19's RAIL half: the row you are standing on is drawn, and a
/// property lane's LABEL is a place you can stand.
///
/// Standing itself shipped in R10 R2 — the address type, the verb routing,
/// the ↑/↓ nav — but only through the frame side: you could press a lane's
/// BAND and nothing else, and nothing on screen said which row had it. The
/// two halves pinned here are what make it a thing you can see and aim,
/// and what the row-order drag will grab next.

/// The widget keys spell the id out, so the tests need it as a STRING too
/// (a `LayerId` cannot be interpolated into a const key).
const _cameraId = 'lane-cam-layer';
const _cameraLayerId = LayerId(_cameraId);
const _drawId = 'lane-draw-layer';
const _drawLayerId = LayerId(_drawId);

Project _project() {
  return Project(
    id: const ProjectId('standing-project'),
    name: 'Standing Project',
    createdAt: DateTime.utc(2026, 8, 7),
    tracks: [
      Track(
        id: const TrackId('standing-track'),
        name: 'Video Track',
        cuts: [
          Cut(
            id: const CutId('standing-cut'),
            name: 'Standing Cut',
            duration: 12,
            canvasSize: const CanvasSize(width: 1280, height: 720),
            camera: CutCamera.empty(),
            layers: [
              Layer(id: _drawLayerId, name: 'Drawing', frames: const []),
              Layer(
                id: _cameraLayerId,
                name: 'Camera',
                kind: LayerKind.camera,
                frames: const [],
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

EditorSessionManager _sessionOf(WidgetTester tester) =>
    timelineSessionOf(tester);

/// The timeline tab alone ([pumpTimelineHost]), as [_pumpApp]'s window lays
/// it — the lanes and where you stand on them are the panel's.
Future<void> _pump(WidgetTester tester) => pumpTimelineHost(
  tester,
  _project(),
  surface: const Size(790, 546),
);

/// The app — where a stroke lands on its canvas.
Future<void> _pumpApp(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1280, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(home: HomePage(initialProject: _project())),
  );
  await tester.pumpAndSettle();
  await tester.drag(
    find.byKey(const ValueKey<String>('dock-resize-bottom')),
    const Offset(0, -520),
  );
  await tester.pumpAndSettle();
}

Future<void> _openLanes(
  WidgetTester tester, {
  String keyPrefix = 'timeline',
  String layerId = _drawId,
}) async {
  await tester.tap(
    find.named('$keyPrefix-lane-toggle-$layerId'),
  );
  await tester.pumpAndSettle();
  final groupToggle = find.named(
    '$keyPrefix-lane-group-toggle-$layerId-transform-group',
  );
  await tester.ensureVisible(groupToggle);
  await tester.pumpAndSettle();
  await tester.tap(groupToggle);
  await tester.pumpAndSettle();
}

Finder _laneLabel(
  String laneId, {
  String keyPrefix = 'timeline',
  String layerId = _drawId,
}) => find.byKey(ValueKey<String>('$keyPrefix-lane-label-$layerId-$laneId'));

/// The label's PLATE — what says "you are standing here".
Color _plateOf(WidgetTester tester, Finder label) {
  final container = tester.widget<Container>(label);
  return (container.decoration! as BoxDecoration).color!;
}

/// Presses the lane's NAME, which is the part of the label that belongs to
/// no control: tapping the cell's centre would be a coin flip between the
/// value readout and empty space.
Future<void> _pressLaneName(
  WidgetTester tester,
  String laneId,
  String name, {
  String keyPrefix = 'timeline',
  String layerId = _drawId,
}) async {
  final label = _laneLabel(laneId, keyPrefix: keyPrefix, layerId: layerId);
  await tester.ensureVisible(label);
  await tester.pumpAndSettle();
  // The sheet stands its names up, so the name is a VerticalWritingText
  // there and a plain Text on the rail — one finder covers both.
  final laneName = find.descendant(
    of: label,
    matching: find.byWidgetPredicate(
      (widget) =>
          (widget is Text && widget.data == name) ||
          (widget is VerticalWritingText && widget.text == name),
    ),
  );
  await tester.tap(laneName, warnIfMissed: false);
  await tester.pumpAndSettle();
}

void main() {
  group('standing on a property lane from its label', () {
    testWidgets('pressing the name takes the lane as the current row, and '
        'leaves the playhead where it was', (tester) async {
      await _pump(tester);
      await _openLanes(tester);
      final session = _sessionOf(tester);
      session.selectFrameIndex(5);
      await tester.pumpAndSettle();
      expect(session.currentRow, isA<LayerRowAddress>());

      await _pressLaneName(tester, 'position', 'Position');

      expect(
        session.currentRow,
        const LaneRowAddress(_drawLayerId, 'position'),
      );
      // Standing is not seeking: a label names a ROW.
      expect(session.currentFrameIndex, 5);
    });

    testWidgets('exactly the current row wears the wash', (tester) async {
      await _pump(tester);
      await _openLanes(tester);
      final washed = railSelectedRowColor(
        Theme.of(tester.element(find.byType(TimelineTabHost))).colorScheme,
      );

      // Nothing stood on yet: every lane is an ordinary plate.
      expect(_plateOf(tester, _laneLabel('position')), AppColors.washDown);
      expect(_plateOf(tester, _laneLabel('scale')), AppColors.washDown);

      await _pressLaneName(tester, 'position', 'Position');

      expect(_plateOf(tester, _laneLabel('position')), washed);
      expect(_plateOf(tester, _laneLabel('scale')), AppColors.washDown);

      // And it MOVES — the row that lost it repaints too.
      await _pressLaneName(tester, 'scale', 'Scale');

      expect(_plateOf(tester, _laneLabel('position')), AppColors.washDown);
      expect(_plateOf(tester, _laneLabel('scale')), washed);
    });

    testWidgets('the group header lights while you stand INSIDE it', (
      tester,
    ) async {
      await _pump(tester);
      await _openLanes(tester);
      final washed = railSelectedRowColor(
        Theme.of(tester.element(find.byType(TimelineTabHost))).colorScheme,
      );
      expect(
        _plateOf(tester, _laneLabel('transform-group')),
        AppColors.washDown,
      );

      await _pressLaneName(tester, 'position', 'Position');

      // The chain reads as a chain: the property AND the group that holds
      // it, in the same wash — which of them you are on is answered on the
      // frame side (user, 2026-08-07: "심플하게 가고싶어").
      expect(_plateOf(tester, _laneLabel('position')), washed);
      expect(_plateOf(tester, _laneLabel('transform-group')), washed);

      // A lane of the SAME group lights its header too; leaving for the
      // header itself keeps it lit and drops the member.
      await _pressLaneName(tester, 'transform-group', 'Transform');
      expect(_plateOf(tester, _laneLabel('transform-group')), washed);
      expect(_plateOf(tester, _laneLabel('position')), AppColors.washDown);
    });

    testWidgets('the frame side marks the LANE, and the layer row gives its '
        'ring up — there is one standing place', (tester) async {
      await _pump(tester);
      await _openLanes(tester);
      const cellRing = ValueKey<String>('timeline-selected-cell');
      const laneMark = ValueKey<String>('timeline-lane-standing-cell');

      // Standing on the layer row: the ring is on the cells.
      expect(find.byKey(cellRing), findsOneWidget);
      expect(find.byKey(laneMark), findsNothing);

      await _pressLaneName(tester, 'position', 'Position');

      // It MOVED — it did not multiply. The layer is still what you draw
      // on; it is no longer where you are standing.
      expect(find.byKey(laneMark), findsOneWidget);
      expect(find.byKey(cellRing), findsNothing);

      // And back: pressing the layer's own row takes it home — on its
      // name's letters, as the middle of a camera's name area is its path
      // button since the names gave a third up (F-409).
      await tester.tap(
        find.descendant(
          of: find.named('timeline-layer-name-$_cameraId'),
          matching: find.text('Camera'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(cellRing), findsOneWidget);
      expect(find.byKey(laneMark), findsNothing);
    });

    testWidgets('R5 #12: standing on a property drops the CELL range — even '
        'on the layer it was drawn on', (tester) async {
      await _pump(tester);
      await _openLanes(tester);
      final session = _sessionOf(tester);
      // ↩️The range was the CAMERA's until the lanes' default moved to the
      // drawing row (2026-08-12) — a lane of another layer, which
      // `selectLayer` drops the range for anyway, so the case this names
      // went unasked.
      session.selectLayer(_drawLayerId);
      session.frameRangeSelection.value = const TimelineFrameRangeSelection(
        layerId: _drawLayerId,
        startIndex: 1,
        endIndexExclusive: 4,
      );
      await tester.pumpAndSettle();

      await _pressLaneName(tester, 'position', 'Position');
      expect(
        session.frameRangeSelection.value,
        isNull,
        reason: 'the layer-select path keeps a range whose LAYER has not '
            'changed, and the row it belongs to had changed anyway',
      );
    });

    testWidgets('R5 #20: the value readouts share ONE right edge, whatever '
        'their names are', (tester) async {
      await _pump(tester);
      // The DRAWING row: an ordinary layer transform, so every lane of the
      // group is really there to line up.
      await _openLanes(tester, layerId: _drawId);

      for (final laneId in ['anchor-point', 'position']) {
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('timeline-lane-label-$_drawId-$laneId')),
        );
        await tester.pumpAndSettle();
      }

      // Where a value ENDS — its last box's pencil, the box's hands standing
      // after it (a pair is two boxes, tool-settings-panel-tidy 2026-10-10).
      double valueRight(String laneId) {
        final first = 'timeline-lane-value-$_drawId-$laneId';
        final second = '$first-1';
        final last = find.byKey(ValueKey<String>(second)).evaluate().isNotEmpty
            ? second
            : first;
        return tester.getRect(find.byKey(ValueKey<String>('$last-edit'))).right;
      }
      double cellRight(String laneId) => tester
          .getRect(
            find.byKey(
              ValueKey<String>('timeline-lane-label-$_drawId-$laneId'),
            ),
          )
          .right;

      // `Anchor Point` is a longer name than `Position`, and that is the
      // whole point: the readouts used to be right-aligned inside HALF of
      // what each name left over, so a longer name moved its number left.
      expect(
        valueRight('anchor-point'),
        moreOrLessEquals(valueRight('position'), epsilon: 0.5),
      );
      // …and the edge they share is the row's own, not some midpoint.
      expect(
        valueRight('position'),
        moreOrLessEquals(cellRight('position') - 8, epsilon: 0.5),
      );
    });

    testWidgets('R5 #11 — THE FOLD LAW: closing something you stand inside '
        'hands the row to whatever swallowed it', (tester) async {
      await _pump(tester);
      await _openLanes(tester);
      await _pressLaneName(tester, 'position', 'Position');
      final session = _sessionOf(tester);
      expect(
        session.currentRow,
        isA<LaneRowAddress>()
            .having((row) => row.layerId, 'layerId', _drawLayerId)
            .having((row) => row.laneId, 'laneId', 'position'),
      );

      // The GROUP closes: its members leave, the header does not — so the
      // header is what you land on.
      await tester.tap(
        find.named('timeline-lane-group-toggle-$_drawId-transform-group'),
      );
      await tester.pumpAndSettle();
      expect(
        session.currentRow,
        isA<LaneRowAddress>()
            .having((row) => row.layerId, 'layerId', _drawLayerId)
            .having((row) => row.laneId, 'laneId', 'transform-group'),
        reason: 'standing on a row that is no longer drawn is what made the '
            'canvas refuse strokes for a lane nobody could see',
      );

      // The whole TWIRL-DOWN closes: every lane goes, so the layer takes it.
      await tester.tap(
        find.named('timeline-lane-toggle-$_drawId'),
      );
      await tester.pumpAndSettle();
      expect(
        session.currentRow,
        isA<LayerRowAddress>().having(
          (row) => row.layerId,
          'layerId',
          _drawLayerId,
        ),
      );
    });

    testWidgets('a fold onto a row the band covers keeps the band: it lives '
        'on the rows it covers (F-263) — the rule a seat\'s stand keeps '
        '(card a-stand-outside-the-conte-band-keeps-it-Q1)', (tester) async {
      await _pump(tester);
      await _openLanes(tester);
      final session = _sessionOf(tester);
      session.selectLayer(_drawLayerId);
      session.frameRangeSelection.value = const TimelineFrameRangeSelection(
        layerId: _drawLayerId,
        startIndex: 1,
        endIndexExclusive: 4,
        rows: [
          LaneRowAddress(_drawLayerId, 'transform-group'),
          LaneRowAddress(_drawLayerId, 'position'),
        ],
      );
      await tester.pumpAndSettle();
      // Stood on from inside the band — a press on the lane's name lets a
      // cell band go whatever it covers (R5 #12).
      session.standOnRow(
        const LaneRowAddress(_drawLayerId, 'position'),
        frameIndex: 2,
      );
      await tester.pumpAndSettle();
      expect(
        session.frameRangeSelection.value,
        isNotNull,
        reason: '⛔premise: a stand inside the band keeps it',
      );

      await tester.tap(
        find.named('timeline-lane-group-toggle-$_drawId-transform-group'),
      );
      await tester.pumpAndSettle();

      expect(
        session.currentRow,
        const LaneRowAddress(_drawLayerId, 'transform-group'),
        reason: '⛔premise: the group swallowed the row stood on',
      );
      expect(session.frameRangeSelection.value, isNotNull);
    });

    testWidgets('R5 #11: folding a group you are NOT inside leaves the '
        'standing row alone', (tester) async {
      await _pump(tester);
      await _openLanes(tester);
      final session = _sessionOf(tester);
      await tester.tap(
        find.named('timeline-layer-name-$_drawId'),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.named('timeline-lane-group-toggle-$_drawId-transform-group'),
      );
      await tester.pumpAndSettle();
      expect(
        session.currentRow,
        isA<LayerRowAddress>().having(
          (row) => row.layerId,
          'layerId',
          _drawLayerId,
        ),
      );
    });

    testWidgets('R5 #4: selecting a SPAN on the lane leaves the standing '
        'mark where it is — the band and the ring answer different '
        'questions', (tester) async {
      await _pump(tester);
      await _openLanes(tester);
      const cellRing = ValueKey<String>('timeline-selected-cell');
      const laneMark = ValueKey<String>('timeline-lane-standing-cell');

      await _pressLaneName(tester, 'position', 'Position');
      expect(find.byKey(laneMark), findsOneWidget);

      final session = _sessionOf(tester);
      session.updateLaneRangeSelectionDrag(
        layerId: _drawLayerId,
        laneId: 'position',
        anchorIndex: 1,
        headIndex: 4,
        spanLaneIds: const [],
      );
      await tester.pumpAndSettle();
      expect(session.laneRangeSelection.value, isNotNull);

      expect(
        find.byKey(laneMark),
        findsOneWidget,
        reason: 'a live span used to switch the lane mark off entirely',
      );
      expect(
        find.byKey(cellRing),
        findsNothing,
        reason: 'and the fallback then put standing back on the LAYER row, '
            'which is a row the model does not have you on',
      );
    });

    testWidgets('a group header stands without twirling; the chevron is what '
        'twirls', (tester) async {
      await _pump(tester);
      await _openLanes(tester);
      final session = _sessionOf(tester);
      expect(
        _laneLabel('position'),
        findsOneWidget,
        reason: 'the group opened, so its members are on screen',
      );

      // The NAME stands on the header and leaves the group open — a header
      // is a row you pick (and, next round, grab), not a switch.
      await _pressLaneName(tester, 'transform-group', 'Transform');

      expect(
        session.currentRow,
        const LaneRowAddress(_drawLayerId, 'transform-group'),
      );
      expect(_laneLabel('position'), findsOneWidget);

      // The chevron still owns the twirl.
      await tester.tap(
        find.named('timeline-lane-group-toggle-$_drawId-transform-group'),
      );
      await tester.pumpAndSettle();
      expect(_laneLabel('position'), findsNothing);
    });

    testWidgets('the X-sheet answers the same press the same way', (
      tester,
    ) async {
      await _pump(tester);
      await tester.tap(
        find.byKey(
          const ValueKey<String>('timeline-orientation-toggle-button'),
        ),
      );
      await tester.pumpAndSettle();
      await _openLanes(tester, keyPrefix: 'xsheet');
      final session = _sessionOf(tester);

      await _pressLaneName(tester, 'position', 'Position', keyPrefix: 'xsheet');

      expect(
        session.currentRow,
        const LaneRowAddress(_drawLayerId, 'position'),
      );
      expect(
        _plateOf(tester, _laneLabel('position', keyPrefix: 'xsheet')),
        railSelectedRowColor(
          Theme.of(tester.element(find.byType(TimelineTabHost))).colorScheme,
        ),
      );
    });
  });

  group('standing on a lane is standing, not a selection that looks like it', () {
    testWidgets('a lane takes no strokes; its layer keeps its picture', (
      tester,
    ) async {
      await _pumpApp(tester);
      final session = _sessionOf(tester);
      // A cel to draw on, so "refused" cannot pass for "nothing here".
      session.selectLayer(_drawLayerId);
      session.createDrawingAtCurrentFrame();
      await tester.pumpAndSettle();

      // The MAIN canvas by key: other brush panels (the tip editor's, the
      // envelope's) are mounted too and would make this ambiguous.
      BrushCanvasPanel canvas() => tester.widget<BrushCanvasPanel>(
        find.byKey(const ValueKey<String>('main-canvas-brush-host')),
      );
      bool canvasTakesStrokes() => canvas().rowAcceptsStrokes;
      bool canvasHasCel() => canvas().celEditable;
      // ⛔AND WHAT IS ACTUALLY PAINTED. The flag above answers "is there a
      // cel"; it stayed true through the whole of 유저 2026-09-12: 「레이어에
      // 서있을땐 그림 제대로 보이는데 트랜스폼에 서면 그림이 사라져」, because
      // what had gone was the live row's PAINTER. The composite tree stands
      // the row up either way, so only this reads what the user sees.
      bool canvasPaintsCel() =>
          tester
              .widget<FramePictureView>(
                theFramesPicture(
                  within: find.byKey(
                    const ValueKey<String>('main-canvas-brush-host'),
                  ),
                ),
              )
              .live?.activeSurfacePainter !=
          null;

      expect(
        canvasTakesStrokes(),
        isTrue,
        reason: 'standing on the drawing row, on its cel',
      );
      expect(canvasPaintsCel(), isTrue, reason: 'the cel is on screen');

      await _openLanes(tester, layerId: _drawId);
      await _pressLaneName(tester, 'position', 'Position', layerId: _drawId);

      expect(session.currentRow, const LaneRowAddress(_drawLayerId, 'position'));
      expect(
        canvasTakesStrokes(),
        isFalse,
        reason: 'a property lane is a row you stand on, not a surface — the '
            'old fudge kept the layer underneath drawable',
      );

      // 🚨H19 (유저 2026-08-23): 「**서있는 곳이 fx행이면 현재 있는 레이어의
      // 그림이 사라짐.** 대체 이딴규칙 누가만드는거지?」
      //
      // ⛔THIS TEST USED TO READ `celEditable` FOR THE LINE ABOVE, because
      // the two questions were one flag — and `celEditable` is the one that
      // stands the interactive view down and leaves a blank canvas. So the
      // very thing this test was calling "refuses strokes" was ALSO erasing
      // the artwork, and the test had no way to see the difference.
      expect(
        canvasHasCel(),
        isTrue,
        reason: '⛔the cel is still THERE — a lane refuses the STROKE, it '
            'does not empty the canvas',
      );
      expect(
        canvasPaintsCel(),
        isTrue,
        reason: '⛔AND IT IS STILL DRAWN. The flag above was already true '
            'while the picture was gone — the painter had gone with the '
            'verbs. Whatever row you stand on, the picture stays.',
      );

      // And back: the layer row takes strokes again.
      await tester.tap(
        find.named('timeline-layer-name-$_drawId'),
      );
      await tester.pumpAndSettle();
      expect(canvasTakesStrokes(), isTrue);
      expect(canvasHasCel(), isTrue);
      expect(canvasPaintsCel(), isTrue);
    });
  });

  group('the current row publishes itself', () {
    test('it fires when the answer moves and stays quiet when it does not', () {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      final layerId = session.layers.first.id;

      var notifications = 0;
      session.standing.currentRowListenable.addListener(
        () => notifications += 1,
      );

      session.selectLayer(layerId);
      final afterLayer = notifications;
      expect(
        session.standing.currentRowListenable.value,
        LayerRowAddress(layerId),
        reason: 'the row you draw on is the row you stand on by default',
      );

      // Standing on a property inside it MOVES the answer — through the
      // timeline's own door: ↩️this stood on the lane through the
      // STORYBOARD's pick (`selectRow`), which wrote both panels' rows at
      // once; each panel stands on its own row now.
      session.standOnRow(LaneRowAddress(layerId, 'position'));
      expect(
        session.standing.currentRowListenable.value,
        LaneRowAddress(layerId, 'position'),
      );
      expect(notifications, greaterThan(afterLayer));

      // Pressing the same lane again is free — the claim on pointer-down
      // fires inside gestures whose contract is silence until release, so
      // "no change" must cost nothing. The layer and its lane are taken in
      // ONE step, so re-standing does not flicker through the layer row.
      final settled = notifications;
      session.standOnRow(LaneRowAddress(layerId, 'position'));
      session.claimTimelineRow();
      expect(notifications, settled);

      // Leaving the lane for its own layer row moves it back, even though
      // the active layer never changed (the notify-free path).
      session.selectLayer(layerId);
      expect(
        session.standing.currentRowListenable.value,
        LayerRowAddress(layerId),
      );
      expect(notifications, greaterThan(settled));
    });
  });

  group('the camera row IS the transform group (㉙)', () {
    testWidgets('it has NO Transform header — one twirl is the whole way in', (
      tester,
    ) async {
      // 유저 2026-08-12: 「카메라는 트랜스폼 헤더나 카메라나 똑같은 유니언의
      // 그룹이란 느낌인데, 중복이니까 카메라레이어는 트랜스폼헤더 삭제하자.」
      //
      // ⚠️This is also why every test above moved its subject to the drawing
      // row: they pin the group-HEADER contracts (the fold law, the header
      // lighting), and the camera stopped being a row that has one.
      await _pump(tester);
      await tester.tap(
        find.named('timeline-lane-toggle-$_cameraId'),
      );
      await tester.pumpAndSettle();

      expect(
        find.named('timeline-lane-group-toggle-$_cameraId-transform-group'),
        findsNothing,
        reason: 'the row already draws its members\' key union — a header on '
            'top of that is the same noun said twice',
      );
      // …and the members are right there, with no second twirl.
      expect(_laneLabel('position', layerId: _cameraId), findsOneWidget);
      expect(_laneLabel('scale', layerId: _cameraId), findsOneWidget);
    });

    testWidgets('the DRAWING row keeps its header — the camera is the '
        'exception, not a new default', (tester) async {
      await _pump(tester);
      await tester.tap(
        find.named('timeline-lane-toggle-$_drawId'),
      );
      await tester.pumpAndSettle();

      expect(
        find.named('timeline-lane-group-toggle-$_drawId-transform-group'),
        findsOneWidget,
      );
    });
  });
}
