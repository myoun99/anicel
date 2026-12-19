import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/block_marker.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_section_defaults.dart'
    show transitionLayerIdForTrack;
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/ruler_marker.dart' show RulerMarkerColor;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart'
    show LayerRowAddress;
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard/storyboard_rows_channel.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/timeline_block_markers.dart'
    show BlockMarkerRibbonPainter;
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart'
    show timelineBigRowRows;

import '../../helpers/storyboard_host.dart';
import '../timeline/timeline_frame_geometry_probe.dart';

/// 🗣️I-186-Q2 (유저 2026-12-04): 「블록이 있는 모든 행」 — on the conte panel
/// too (block-markers-5): its S rows and its transition row wear their
/// blocks' markers, and a marker there is pressed, dragged, opened and
/// deleted as the timeline's is — the same verbs, its press read on the
/// track's axis, which is those rows' own.
const _trackId = TrackId('bm5-track');
const _se = LayerId('bm5-s');
final _transition = transitionLayerIdForTrack(_trackId);
const _pink = BlockMarker(color: RulerMarkerColor.pink);

/// Two cuts, [0,16) and [16,32) — the S row's sound at 18 holds a marker
/// on its first cell, the transition row's O.L at 14 one on its second.
Project _project() => Project(
  id: const ProjectId('bm5-project'),
  name: 'Markers',
  createdAt: DateTime.utc(2026, 12, 9),
  tracks: [
    Track(
      id: _trackId,
      name: 'Video',
      cuts: [
        for (final name in ['one', 'two'])
          Cut(
            id: CutId('bm5-$name'),
            name: name,
            duration: 16,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              Layer(
                id: LayerId('bm5-$name-cel'),
                name: 'A',
                frames: const [],
                timeline: const {},
              ),
            ],
          ),
      ],
      seLayers: [
        Layer(
          id: _se,
          name: 'S1',
          kind: LayerKind.se,
          frames: [Frame(id: const FrameId('voice'), duration: 6)],
          timeline: const {
            18: TimelineExposure.drawing(
              FrameId('voice'),
              length: 6,
              markers: {0: _pink},
            ),
          },
        ),
      ],
      transitionLayer: Layer(
        id: transitionLayerIdForTrack(_trackId),
        name: 'Transition',
        frames: const [],
        timeline: const {},
        kind: LayerKind.transition,
        instructions: const {
          14: InstructionEvent(
            instructionId: 'ol',
            length: 4,
            markers: {1: _pink},
          ),
        },
      ),
    ),
  ],
);

void main() {
  Finder ribbon(LayerId row) => find.byKey(
    ValueKey<String>('storyboard-block-marker-$row-#0'),
  );
  // Its ribbon's paint, in the band of its cell — the rest of the cell is
  // the block's.
  Finder paint(LayerId row) => find.descendant(
    of: ribbon(row),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint && widget.painter is BlockMarkerRibbonPainter,
    ),
  );
  // Where a hand takes a marker.
  Offset grip(WidgetTester tester, LayerId row) =>
      tester.getCenter(paint(row));
  double ppfOf(WidgetTester tester) => tester
      .widget<StoryboardPanel>(find.byType(StoryboardPanel))
      .pixelsPerFrame;
  Map<int, BlockMarker> soundMarkers(EditorSessionManager session) => session
      .activeTrack
      .seLayers
      .firstWhere((layer) => layer.id == _se)
      .timeline[18]!
      .markers;
  Map<int, BlockMarker> spanMarkers(EditorSessionManager session) =>
      session.activeTrack.transitionLayer.instructions[14]!.markers;

  Future<EditorSessionManager> pump(
    WidgetTester tester, {
    StoryboardRowsChannel? rowsChannel,
  }) => pumpStoryboardHost(
    tester,
    _project(),
    surface: const Size(1900, 800),
    rowsChannel: rowsChannel,
  );

  testWidgets('the S row and the transition row wear their markers, each '
      'on its cell of the track', (tester) async {
    await pump(tester);
    final ppf = ppfOf(tester);
    for (final (row, frame) in [(_se, 18), (_transition, 15)]) {
      expect(ribbon(row), findsOneWidget, reason: '$row');
      final first = tester.getRect(ribbon(_se)).left - 18 * ppf;
      expect(
        tester.getRect(ribbon(row)).left,
        moreOrLessEquals(first + frame * ppf, epsilon: 1),
        reason: '$row: frame $frame',
      );
    }
  });

  for (final (name, row, read, from) in [
    ('the S row', _se, soundMarkers, 0),
    ('the transition row', _transition, spanMarkers, 1),
  ]) {
    testWidgets('🗣️I-186-Q3: a drag on $name\'s marker moves it by whole '
        'frames of the track, as one step', (tester) async {
      final session = await pump(tester);
      final ppf = ppfOf(tester);
      final hand = await tester.startGesture(
        grip(tester, row),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      for (var step = 0; step < 2; step += 1) {
        await hand.moveBy(Offset(ppf, 0));
        await tester.pump();
      }
      await hand.up();
      await tester.pumpAndSettle();

      expect(read(session), {from + 2: _pink}, reason: 'two cells on');
      session.undo();
      await tester.pumpAndSettle();
      expect(read(session), {from: _pink}, reason: 'one step');
    });
  }

  for (final (name, row, read, from) in [
    ('S row', _se, soundMarkers, 0),
    ('transition row', _transition, spanMarkers, 1),
  ]) {
    testWidgets('🗣️I-186 (유저 2026-12-08): 「썸네일모드시 … 마커 크기는 유지」 — '
        'a big $name\'s markers keep their size, in the panel and folded to '
        'its one row, and are taken there by the hand', (tester) async {
      final channel = StoryboardRowsChannel();
      final session = await pump(tester, rowsChannel: channel);
      final cell = tester.getSize(ribbon(row)).height;
      final marker = tester.getSize(paint(row)).height;
      session.railView.bigRowIds.value = {row};
      await tester.pumpAndSettle();
      expect(
        tester.getSize(ribbon(row)).height,
        moreOrLessEquals(cell * timelineBigRowRows, epsilon: 2),
        reason: '⛔premise: the row stands big',
      );
      expect(
        tester.getSize(paint(row)).height,
        moreOrLessEquals(marker, epsilon: 1),
      );

      final ppf = ppfOf(tester);
      final hand = await tester.startGesture(
        grip(tester, row),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      for (var step = 0; step < 2; step += 1) {
        await hand.moveBy(Offset(ppf, 0));
        await tester.pump();
      }
      await hand.up();
      await tester.pumpAndSettle();
      expect(read(session), {from + 2: _pink}, reason: 'two cells on');

      // Folded to the row stood on (`StoryboardRowsChannel.foldedRowFor`).
      final folded = channel.foldedRowFor(LayerRowAddress(row))!;
      final geometry = testFrameGeometry(
        frameCellExtent: ppf,
        frameEndIndexExclusive: 32,
      );
      addTearDown(geometry.dispose);
      final strip = folded.frames!(
        tester.element(find.byType(StoryboardPanel)),
        geometry,
      );
      final theme = Theme.of(tester.element(find.byType(StoryboardPanel)));
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: 800, height: folded.height, child: strip),
            ),
          ),
        ),
      );
      expect(
        tester.getSize(ribbon(row)).height,
        greaterThan(cell * 2),
        reason: '⛔premise: folded it stands big too',
      );
      expect(
        tester.getSize(paint(row)).height,
        moreOrLessEquals(marker, epsilon: 1),
      );
    });
  }

  testWidgets('🗣️I-186-Q3: while the hand holds it, the S row draws its '
      'marker where the drag has it — the track\'s own row', (tester) async {
    await pump(tester);
    final ppf = ppfOf(tester);
    final before = tester.getRect(ribbon(_se)).left;
    final hand = await tester.startGesture(
      grip(tester, _se),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 0; step < 2; step += 1) {
      await hand.moveBy(Offset(ppf, 0));
      await tester.pump();
    }
    expect(
      tester.getRect(ribbon(_se)).left,
      moreOrLessEquals(before + 2 * ppf, epsilon: 1),
    );
    await hand.up();
    await tester.pumpAndSettle();
  });

  testWidgets('🗣️I-202: a double tap on an S row\'s marker opens its own '
      'window, and its menu\'s Delete takes it off', (tester) async {
    final session = await pump(tester);
    final at = grip(tester, _se);
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('block-marker-text-field')),
      findsOneWidget,
      reason: 'the marker\'s window',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    final hand = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pump();
    await hand.up();
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('press-menu-marker-delete')),
    );
    await tester.pumpAndSettle();
    expect(soundMarkers(session), isEmpty);
    expect(ribbon(_se), findsNothing);
  });
}
