import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kMiddleMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/ruler_marker.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/canvas/canvas_view_hold.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';

import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';
import 'timeline_ruler_probe.dart';

/// 🗣️a-ruler-scrub-waits-out-the-drag-slop (유저 2026-12-02): 「룰러
/// 스크럽할때, 첫 클릭후 일부px이동해야 스크럽 이동하도록 되있는거같은데
/// 맞아? 이거 전혀 필요없는 동작인데 … 스크럽은 바로 이동해야 의미있는건데.
/// 작은줌에서 특히심해」.
///
/// The table, by real input on the three strips the one scrub area serves
/// — the ruler across, the X-sheet's rail down and the conte panel's ruler:
/// pen · finger · mouse × the first move, the edge's auto-pan, a press on a
/// marker, a press that pans — and the ruler's double click, which a pen's
/// tremor must not take from it.
void main() {
  Project project() => Project(
    id: const ProjectId('scrub'),
    name: 'Scrub',
    createdAt: DateTime.utc(2026, 12, 2),
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'Video',
        cuts: [
          for (final name in ['a', 'b'])
            Cut(
              id: CutId('cut-$name'),
              name: name,
              duration: 240,
              canvasSize: const CanvasSize(width: 640, height: 360),
              layers: [
                Layer(id: LayerId('$name-cel'), name: 'A', frames: const []),
              ],
            ),
        ],
      ),
    ],
  );

  Offset along(Axis axis, double distance) =>
      offsetAlong(axis, along: distance, across: 0);

  double lengthOf(Axis axis, Rect cell) => extentAlong(axis, cell.size);

  final strips = <_Strip>[
    _Strip(
      name: 'the ruler across',
      axis: Axis.horizontal,
      markerLayer: 'timeline-ruler-markers',
      pump: (tester, {pixelsPerFrame}) => pixelsPerFrame == null
          ? pumpTimelineHost(tester, project())
          : pumpTimelineHost(
              tester,
              project(),
              pixelsPerFrame: pixelsPerFrame,
            ),
      cell: timelineHeaderGlobalRect,
      playhead: (session) => session.currentFrameIndex,
      holder: (session) => RulerMarkerHolder.cut(session.activeCutId!),
      surface: const Size(1400, 700),
    ),
    _Strip(
      name: 'the X-sheet\'s rail',
      axis: Axis.vertical,
      markerLayer: 'xsheet-rail-markers',
      pump: (tester, {pixelsPerFrame}) => pumpTimelineHost(
        tester,
        project(),
        orientation: TimelineOrientation.vertical,
      ),
      cell: xsheetFrameRowGlobalRect,
      playhead: (session) => session.currentFrameIndex,
      holder: (session) => RulerMarkerHolder.cut(session.activeCutId!),
      surface: const Size(1400, 700),
    ),
    _Strip(
      name: 'the conte panel\'s ruler',
      axis: Axis.horizontal,
      markerLayer: 'timeline-ruler-markers',
      pump: (tester, {pixelsPerFrame}) => pixelsPerFrame == null
          ? pumpStoryboardHost(tester, project())
          : pumpStoryboardHost(
              tester,
              project(),
              pixelsPerFrame: pixelsPerFrame,
            ),
      cell: timelineHeaderGlobalRect,
      playhead: (session) => session.playheadCursors.trackFrameNow() ?? -1,
      holder: (_) => const RulerMarkerHolder.timeline(),
      surface: const Size(1500, 800),
    ),
  ];

  /// Lets a double click's window go by, so a test that ends on a press of
  /// the ruler leaves no window open behind it.
  Future<void> rest(WidgetTester tester) =>
      tester.pump(const Duration(milliseconds: 500));

  tearDown(() {
    CanvasViewHold.held.value = null;
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });

  for (final strip in strips) {
    group(strip.name, () {
      for (final kind in const [
        PointerDeviceKind.stylus,
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
      ]) {
        testWidgets('🚨${kind.name}: the playhead follows the FIRST move — '
            'a few px over the next cell\'s line is the next frame, with '
            'the pointer still down', (tester) async {
          final session = await strip.pump(tester);
          const pressed = 3;
          final cell = strip.cell(tester, pressed);
          final gesture = await tester.startGesture(
            strip.nearItsEnd(cell),
            kind: kind,
          );
          await tester.pump();
          expect(strip.playhead(session), pressed, reason: 'the press');

          await gesture.moveBy(along(strip.axis, 4));
          await tester.pump();
          expect(
            strip.playhead(session),
            pressed + 1,
            reason: '4px — inside every device\'s drag slop',
          );

          await gesture.moveBy(along(strip.axis, lengthOf(strip.axis, cell)));
          await tester.pump();
          expect(strip.playhead(session), pressed + 2, reason: 'and on');
          await gesture.up();
          await tester.pump();
          expect(strip.playhead(session), pressed + 2);
          await rest(tester);
        });
      }

      testWidgets('🚨touch, one finger left as the app ships it (not the '
          'drawing hand): a finger scrubs from its first move as a pen does '
          '— the ruler is no edit, so the one-finger mode is not asked', (
        tester,
      ) async {
        AppInput.settings.value = const AppInputSettings();
        expect(AppInput.touchDraws, isFalse, reason: 'premise');
        final session = await strip.pump(tester);
        const pressed = 3;
        final cell = strip.cell(tester, pressed);
        final gesture = await tester.startGesture(
          strip.nearItsEnd(cell),
          kind: PointerDeviceKind.touch,
        );
        await tester.pump();
        await gesture.moveBy(along(strip.axis, 4));
        await tester.pump();
        expect(strip.playhead(session), pressed + 1);
        await gesture.up();
        await tester.pump();
        await rest(tester);
      });

      testWidgets('🚨stylus: the edge pulls the frames on, the first moves '
          'scrubbing on the way there — held still there, they hold', (
        tester,
      ) async {
        final session = await strip.pump(tester);
        final first = strip.cell(tester, 0);
        final pressed = strip.cell(tester, 2);
        final gesture = await tester.startGesture(
          strip.numbers(pressed),
          kind: PointerDeviceKind.stylus,
        );
        await tester.pump();
        await gesture.moveBy(along(strip.axis, lengthOf(strip.axis, first)));
        await tester.pump();
        expect(strip.playhead(session), 3, reason: 'the first move');

        // On past the strip's far end, a step at a time.
        final farEnd = extentAlong(strip.axis, strip.surface);
        final at = strip.numbers(strip.cell(tester, 3));
        await gesture.moveTo(
          offsetAlong(
            strip.axis,
            along: farEnd + 20,
            across: partAcross(strip.axis, at),
          ),
        );
        await tester.pump();
        for (var step = 0; step < 6; step += 1) {
          await gesture.moveBy(along(strip.axis, 2));
          await tester.pump(const Duration(milliseconds: 16));
        }
        // 🗣️H104 ❌ (검증/서피스 2026-12-04): held still there, the frames
        // flowed on till it let go — moves that go nowhere come on to a
        // still hand.
        final reached = startAlong(strip.axis, strip.cell(tester, 0));
        for (var still = 0; still < 3; still += 1) {
          await gesture.moveBy(Offset.zero);
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(
          startAlong(strip.axis, strip.cell(tester, 0)),
          reached,
          reason: 'a hand held still holds the frames still',
        );
        await gesture.up();
        await tester.pumpAndSettle();

        final moved =
            startAlong(strip.axis, strip.cell(tester, 0)) -
            startAlong(strip.axis, first);
        expect(moved, lessThan(0), reason: 'the frames came on');
        expect(strip.playhead(session), greaterThan(3));
        await rest(tester);
      });

      for (final kind in const [
        PointerDeviceKind.stylus,
        PointerDeviceKind.touch,
      ]) {
        testWidgets('🚨${kind.name}: a press on a marker is the marker\'s — '
            'its first move moves the marker, never the playhead', (
          tester,
        ) async {
          final session = await strip.pump(tester);
          final holder = strip.holder(session);
          final markers = RulerMarkers.settled(const [
            RulerMarker(start: 4, length: 2, text: 'ab'),
          ]);
          session.rulerMarkers.setMarkers(holder, markers);
          await tester.pump();
          final ribbon = find.descendant(
            of: find.byKey(ValueKey<String>(strip.markerLayer)),
            matching: find.byKey(const ValueKey<String>('ruler-marker-0')),
          );
          final cell = lengthOf(strip.axis, strip.cell(tester, 4));
          final stoodOn = strip.playhead(session);

          final gesture = await tester.startGesture(
            tester.getCenter(ribbon),
            kind: kind,
          );
          await tester.pump();
          await gesture.moveBy(along(strip.axis, 3));
          await tester.pump();
          await gesture.moveBy(along(strip.axis, cell * 2));
          await tester.pump();
          expect(
            session.dragPreview.value,
            RulerMarkerDragPreview(holder: holder, markers: markers.moved(0, 2)),
          );
          await gesture.up();
          await tester.pump();
          expect(session.rulerMarkers.markersOn(holder), markers.moved(0, 2));
          expect(strip.playhead(session), stoodOn, reason: 'no scrub');
          await rest(tester);
        });
      }

      testWidgets('⛔a press that pans is the pan\'s: a wheel click mapped to '
          '「손바닥」 and a press with the hand held scrub nothing', (
        tester,
      ) async {
        final session = await strip.pump(tester);
        final cell = strip.cell(tester, 3);
        final stoodOn = strip.playhead(session);
        expect(stoodOn, isNot(3), reason: 'premise');

        final wheel = await tester.startGesture(
          strip.numbers(cell),
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await tester.pump();
        await wheel.moveBy(along(strip.axis, 4));
        await tester.pump();
        await wheel.moveBy(along(strip.axis, lengthOf(strip.axis, cell) * 3));
        await tester.pump();
        await wheel.up();
        await tester.pump();
        expect(strip.playhead(session), stoodOn, reason: 'the wheel click');
        await rest(tester);

        CanvasViewHold.held.value = ViewHold.pan;
        await tester.pump();
        for (final kind in const [
          PointerDeviceKind.mouse,
          PointerDeviceKind.stylus,
        ]) {
          final hand = await tester.startGesture(
            strip.numbers(strip.cell(tester, 3)),
            kind: kind,
          );
          await tester.pump();
          await hand.moveBy(along(strip.axis, 4));
          await tester.pump();
          await hand.moveBy(
            along(strip.axis, lengthOf(strip.axis, cell) * 3),
          );
          await tester.pump();
          await hand.up();
          await tester.pump();
          expect(
            strip.playhead(session),
            stoodOn,
            reason: '${kind.name} with the hand held',
          );
          await rest(tester);
        }
      });
    });
  }

  group('at a small zoom', () {
    for (final strip in strips.where((strip) => strip.axis == Axis.horizontal)) {
      testWidgets('🚨${strip.name}, stylus: a cell over is a frame over — '
          'the cells narrower than the slop are where it was worst', (
        tester,
      ) async {
        final session = await strip.pump(tester, pixelsPerFrame: 4);
        final cell = strip.cell(tester, 10);
        expect(cell.width, lessThan(18), reason: 'premise: under the slop');
        final gesture = await tester.startGesture(
          strip.numbers(cell),
          kind: PointerDeviceKind.stylus,
        );
        await tester.pump();
        expect(strip.playhead(session), 10);
        await gesture.moveBy(Offset(cell.width, 0));
        await tester.pump();
        expect(strip.playhead(session), 11);
        await gesture.moveBy(Offset(cell.width, 0));
        await tester.pump();
        expect(strip.playhead(session), 12);
        await gesture.up();
        await tester.pump();
        await rest(tester);
      });
    }
  });

  group('the ruler\'s double click', () {
    for (final kind in const [
      PointerDeviceKind.stylus,
      PointerDeviceKind.mouse,
    ]) {
      testWidgets('🚨${kind.name}: a tremor under the first press is still a '
          'press — two of them on one cell open the marker window', (
        tester,
      ) async {
        // ↩️F-670 (유저 2026-12-09): 「룰러 더블클릭으로 열리는거 없애고」
        // — a double click opens the marker standing over the cell and makes
        // none where none stands, so the window it opens is that marker's.
        final session = await pumpTimelineHost(tester, project());
        session.rulerMarkers.setMarkers(
          RulerMarkerHolder.cut(session.activeCutId!),
          RulerMarkers.settled(const [
            RulerMarker(start: 5, length: 1, text: 'ab'),
          ]),
        );
        await tester.pump();
        final cell = timelineHeaderGlobalRect(tester, 5);
        final at = Offset(cell.center.dx, cell.bottom - 4);
        for (var press = 0; press < 2; press += 1) {
          final gesture = await tester.startGesture(at, kind: kind);
          await tester.pump();
          await gesture.moveBy(const Offset(0.5, 0.5));
          await tester.pump();
          await gesture.up();
          await tester.pump(const Duration(milliseconds: 60));
        }
        await tester.pumpAndSettle();
        expect(
          find.text(AppText.strings.rulerMarkerEditTitle),
          findsOneWidget,
        );
      });
    }
  });
}

/// One of the strips the scrub area serves, as a test drives it.
class _Strip {
  const _Strip({
    required this.name,
    required this.axis,
    required this.markerLayer,
    required this.pump,
    required this.cell,
    required this.playhead,
    required this.holder,
    required this.surface,
  });

  final String name;
  final Axis axis;
  final String markerLayer;
  final Future<EditorSessionManager> Function(
    WidgetTester tester, {
    double? pixelsPerFrame,
  })
  pump;

  /// The global rect of [frame]'s cell.
  final Rect Function(WidgetTester tester, int frame) cell;
  final int Function(EditorSessionManager session) playhead;
  final RulerMarkerHolder Function(EditorSessionManager session) holder;
  final Size surface;

  /// A point of [cell] in the half the numbers stand in — where a press
  /// scrubs, a marker or none.
  Offset numbers(Rect cell) => offsetAlong(
    axis,
    along: partAlong(axis, cell.center),
    across: _numbersAcross(cell),
  );

  /// The numbers' half of [cell], 2px short of its far line.
  Offset nearItsEnd(Rect cell) => offsetAlong(
    axis,
    along: endAlong(axis, cell) - 2,
    across: _numbersAcross(cell),
  );

  /// Three quarters of the way across [cell]: the numbers' half, the
  /// markers' being the leading one (I-169-Q1).
  double _numbersAcross(Rect cell) =>
      startAcross(axis, cell) + extentAcross(axis, cell.size) * 0.75;
}
