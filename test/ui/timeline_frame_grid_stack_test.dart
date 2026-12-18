import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/ui/layout/device_grid.dart';
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart';
import 'package:anicel/src/ui/timeline/timeline_body_cut_end_boundary.dart';
import 'package:anicel/src/ui/timeline/timeline_body_norishiro_boundary.dart';
import 'package:anicel/src/ui/timeline/timeline_cut_end_handle.dart'
    show TimelineCutEndDragCallbacks, TimelineNoriShiro;
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart'
    show CutTrimDragPreview, TimelineDragPreview;
import 'package:anicel/src/ui/timeline/timeline_frame_coordinate_policy.dart'
    show timelineFrameEdge, timelineFrameEdgeOnTheGrid;
import 'package:anicel/src/ui/timeline/timeline_frame_grid_stack.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_screen.dart';
import 'package:anicel/src/ui/widgets/tick_layer.dart';

void main() {
  const rowsBodyKey = ValueKey<String>('test-rows-body');
  const playheadKey = ValueKey<String>('test-playhead');
  const gridSheetKey = ValueKey<String>('test-grid-sheet');
  const cutEndBoundaryKey = ValueKey<String>('timeline-cut-end-boundary');

  group('TimelineFrameGridStack', () {
    testWidgets('renders the provided rows body', (tester) async {
      await _pumpFrameGridStack(tester);

      expect(find.byKey(rowsBodyKey), findsOneWidget);
    });

    testWidgets('the static cut-end line sits at the cut end', (tester) async {
      // ONE fact, derived: playback frames × cell extent. The stack used to
      // take the same number as a second parameter and trust it to agree.
      await _pumpFrameGridStack(tester, frameCellExtent: 24, frameCount: 10);

      final positioned = tester.widget<Positioned>(
        find.descendant(
          of: find.byKey(cutEndBoundaryKey),
          matching: find.byType(Positioned),
        ),
      );

      expect(positioned.left, 240);
    });

    // 🔬an-eye-toggle-holds-the-ui-thread (11-18, step 3c): the marks keep
    // themselves while what they are drawn from stands. The folded row asks
    // no のりしろ where none is drawn, so there the cut's length is the one
    // fact a trim moves.
    testWidgets('the cut-end line keeps itself for the same cut, and '
        'follows a new length', (tester) async {
      TimelineBodyCutEndBoundary line() =>
          tester.widget(find.byType(TimelineBodyCutEndBoundary));
      await _pumpFrameGridStack(tester, frameCount: 10);
      final before = line();

      await _pumpFrameGridStack(tester, frameCount: 10);
      expect(identical(line(), before), isTrue);

      await _pumpFrameGridStack(tester, frameCount: 14);
      expect(line().left, 14 * 24);
    });

    // ...and each thing they are drawn from, moved alone, builds them
    // again. ⚠️A fact the overlay drops is a row here that goes red.
    group('the marks hear each thing they are drawn from, alone:', () {
      TimelineNoriShiro margin() => (drawnFrameCount: 12, label: '');
      TimelineNoriShiro sameMargin() => (drawnFrameCount: 12, label: '');
      final trim = TimelineCutEndDragCallbacks(
        cutId: const CutId('cut-1'),
        onBegin: () => true,
        onUpdate: (_) {},
        onEnd: () {},
        onCancel: () {},
      );
      final moves =
          <
            String,
            (
              Future<void> Function(WidgetTester tester) still,
              Future<void> Function(
                WidgetTester tester,
                ValueListenable<TimelineDragPreview?> channel,
              )
              moved,
            )
          >{
            'their axis': (
              _pumpFrameGridStack,
              (tester, _) => _pumpFrameGridStack(tester, axis: Axis.vertical),
            ),
            'their cell (a zoom)': (
              _pumpFrameGridStack,
              (tester, _) => _pumpFrameGridStack(tester, frameCellExtent: 30),
            ),
            'the margin they ask, though it answers the same': (
              (tester) => _pumpFrameGridStack(tester, noriShiro: margin),
              (tester, _) => _pumpFrameGridStack(tester, noriShiro: sameMargin),
            ),
            'the device grid they stand on': (
              _pumpFrameGridStack,
              (tester, _) => _pumpFrameGridStack(tester, ratio: 1.5),
            ),
            'a trim\'s hooks': (
              _pumpFrameGridStack,
              (tester, _) => _pumpFrameGridStack(tester, cutEndDrag: trim),
            ),
            'a trim\'s preview': (
              (tester) => _pumpFrameGridStack(tester, cutEndDrag: trim),
              (tester, channel) => _pumpFrameGridStack(
                tester,
                cutEndDrag: trim,
                dragPreview: channel,
              ),
            ),
          };
      for (final MapEntry(key: name, value: (still, moved))
          in moves.entries) {
        testWidgets(name, (tester) async {
          final channel = ValueNotifier<TimelineDragPreview?>(null);
          addTearDown(channel.dispose);
          TimelineBodyCutEndBoundary line() =>
              tester.widget(find.byType(TimelineBodyCutEndBoundary));
          await still(tester);
          final kept = line();
          await still(tester);
          expect(
            identical(line(), kept),
            isTrue,
            reason: '⛔premise: the same facts keep them',
          );

          await moved(tester, channel);

          expect(identical(line(), kept), isFalse);
        });
      }
    });

    // What a trim in flight says, the three marks say with it: heard above
    // is not followed — a channel the marks rebuild for and never read
    // left them on the committed end (a mutant, 12-03).
    testWidgets('a trim in flight carries the end line, the のりしろ line and '
        'the wash to where it leaves the cut', (tester) async {
      final channel = ValueNotifier<TimelineDragPreview?>(null);
      addTearDown(channel.dispose);
      TimelineNoriShiro margin() => (drawnFrameCount: 12, label: '');
      await _pumpFrameGridStack(
        tester,
        frameCount: 10,
        noriShiro: margin,
        cutEndDrag: TimelineCutEndDragCallbacks(
          cutId: const CutId('cut-1'),
          onBegin: () => true,
          onUpdate: (_) {},
          onEnd: () {},
          onCancel: () {},
        ),
        dragPreview: channel,
      );

      channel.value = CutTrimDragPreview(
        previewDurations: {const CutId('cut-1'): 14},
      );
      await tester.pump();

      expect(
        tester
            .widget<TimelineBodyCutEndBoundary>(
              find.byType(TimelineBodyCutEndBoundary),
            )
            .left,
        14 * 24,
      );
      final noriShiro = tester.widget<TimelineBodyNoriShiroBoundary>(
        find.byType(TimelineBodyNoriShiroBoundary),
      );
      expect((noriShiro.cutEnd, noriShiro.left), (14.0 * 24, 16.0 * 24));
      expect(
        tester
            .widget<TimelineOutsideCutWash>(
              find.byType(TimelineOutsideCutWash),
            )
            .outsideStart,
        16 * 24,
      );
    });

    // 🗣️cut-blocks-need-a-line-between-them (검증/서피스 2026-12-02): 「맞닿은
    // 두 컷의 틈 사이 가운데에 물리 1px 회색 이음」. A row's last block ends on
    // the device grid (timelineFrameEdgeOnTheGrid), so what stands where the
    // film stops stands there too — half a device pixel off it, the red line
    // ate into the block's end (12-03, BFAC86). 7 frames of 3px end at 21,
    // 9 at 27: off the grid at each ratio.
    for (final ratio in [1.25, 1.5, 1.75]) {
      testWidgets('at $ratio, the end line, the のりしろ line and the wash '
          'stand where the last block ends', (tester) async {
        double blockEnd(int frames) => timelineFrameEdgeOnTheGrid(
          timelineFrameEdge(frames, 3),
          3,
          DeviceGrid(ratio),
        );
        TimelineNoriShiro margin() => (drawnFrameCount: 9, label: '');
        await _pumpFrameGridStack(
          tester,
          frameCellExtent: 3,
          frameCount: 7,
          noriShiro: margin,
          ratio: ratio,
        );

        expect(
          tester
              .widget<TimelineBodyCutEndBoundary>(
                find.byType(TimelineBodyCutEndBoundary),
              )
              .left,
          closeTo(blockEnd(7), 1e-9),
        );
        final noriShiro = tester.widget<TimelineBodyNoriShiroBoundary>(
          find.byType(TimelineBodyNoriShiroBoundary),
        );
        expect(noriShiro.cutEnd, closeTo(blockEnd(7), 1e-9));
        expect(noriShiro.left, closeTo(blockEnd(9), 1e-9));
        expect(
          tester
              .widget<TimelineOutsideCutWash>(
                find.byType(TimelineOutsideCutWash),
              )
              .outsideStart,
          closeTo(blockEnd(9), 1e-9),
          reason: 'the wash begins behind the のりしろ line',
        );
      });
    }

    // The slot gives the playhead its length along the frames and leaves its
    // thickness to it — read from where it lands, not from the slot's
    // spelling. The test playhead is 200 square, so neither is its own.
    testWidgets('the playhead spans the frame axis — horizontal', (
      tester,
    ) async {
      await _pumpFrameGridStack(tester, playheadExtent: 300);

      final origin = tester.getTopLeft(find.byType(TimelineFrameGridStack));
      final playhead = tester.getRect(find.byKey(playheadKey));
      expect(playhead.topLeft - origin, Offset.zero);
      expect(playhead.width, 300, reason: 'as long as the frames run');
      expect(playhead.height, 200, reason: 'as thick as it is itself');
    });

    testWidgets('the playhead spans the frame axis — vertical', (tester) async {
      await _pumpFrameGridStack(
        tester,
        axis: Axis.vertical,
        playheadExtent: 300,
      );

      final origin = tester.getTopLeft(find.byType(TimelineFrameGridStack));
      final playhead = tester.getRect(find.byKey(playheadKey));
      expect(playhead.topLeft - origin, Offset.zero);
      expect(playhead.height, 300, reason: 'as long as the frames run');
      expect(playhead.width, 200, reason: 'as thick as it is itself');
    });

    testWidgets('every overlay is turned with the stack', (tester) async {
      await _pumpFrameGridStack(tester, axis: Axis.vertical);

      final wash = tester.widget<TimelineOutsideCutWash>(
        find.byType(TimelineOutsideCutWash),
      );
      expect(wash.axis, Axis.vertical);
      expect(
        tester
            .widget<TimelineBodyNoriShiroBoundary>(
              find.byType(TimelineBodyNoriShiroBoundary),
            )
            .axis,
        Axis.vertical,
      );
      expect(
        tester
            .widget<TimelineBodyCutEndBoundary>(
              find.byType(TimelineBodyCutEndBoundary),
            )
            .axis,
        Axis.vertical,
      );
    });

    testWidgets('preserves stack child order', (tester) async {
      await _pumpFrameGridStack(tester);

      final stack = tester.widget<Stack>(find.byType(Stack).first);

      // The user's layer order (2026-08-02): where the film STOPS is stated
      // over everything, so the wash, the のりしろ mark and the cut-end line
      // are the top layers and the cursor/selection sits under them. No grip
      // here — nothing is being trimmed. They ride ONE tick layer over the
      // rest (F-244: a drag step lays out and paints alone).
      expect(stack.children, hasLength(4));
      expect((stack.children[0] as Positioned).child, isA<IgnorePointer>());
      expect(
        (stack.children[1] as TimelineGridScreenHost).child.key,
        rowsBodyKey,
      );
      final playheadPositioned = stack.children[2] as Positioned;
      // The playhead brings its own layer (the cursor layer is a
      // `TickLayer`), so the slot adds none: only the box that gives it its
      // length stands between them.
      expect((playheadPositioned.child as SizedBox).child!.key, playheadKey);
      final overlay = stack.children[3] as TickOverlay;
      final marks = overlay.keptChildren!();
      expect(marks, hasLength(3));
      expect(marks[0], isA<TimelineOutsideCutWash>());
      expect(marks[1], isA<TimelineBodyNoriShiroBoundary>());
      expect(marks[2], isA<TimelineBodyCutEndBoundary>());
    });

    // ↩️The stack wrapped the sheet in a tick layer once, for a stand
    // rebuilt it whole (a-row-pick-breaks-the-timeline-dock-image, 11-06).
    // A stand changes only the rows it lights now, which the sheet draws
    // on a live tick of its own (`TimelineRowsGridSheet`); the rest of the
    // sheet stands still, so the stack adds nothing to it.
    testWidgets('the grid sheet stands in the stack with no tick of its own', (
      tester,
    ) async {
      await _pumpFrameGridStack(tester);

      // The DIRECT wrap, not "some ancestor" — MaterialApp puts boundaries
      // of its own above the stack.
      final stack = tester.widget<Stack>(find.byType(Stack).first);
      final slot = (stack.children[0] as Positioned).child as IgnorePointer;
      expect(slot.child!.key, gridSheetKey);
    });

    testWidgets('does not duplicate stable keys', (tester) async {
      await _pumpFrameGridStack(tester);

      expect(find.byKey(cutEndBoundaryKey), findsOneWidget);
      expect(find.byKey(rowsBodyKey), findsOneWidget);
      expect(find.byKey(playheadKey), findsOneWidget);
    });
  });
}

Future<void> _pumpFrameGridStack(
  WidgetTester tester, {
  Axis axis = Axis.horizontal,
  double playheadExtent = 480,
  double frameCellExtent = 24,
  int frameCount = 10,
  TimelineNoriShiro Function()? noriShiro,
  TimelineCutEndDragCallbacks? cutEndDrag,
  ValueListenable<TimelineDragPreview?>? dragPreview,
  double ratio = 1,
}) async {
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SizedBox(
          width: 480,
          height: 480,
          child: TimelineFrameGridStack(
            axis: axis,
            rowsBody: const SizedBox(
              key: ValueKey<String>('test-rows-body'),
              width: 480,
              height: 480,
            ),
            gridSheet: const SizedBox(
              key: ValueKey<String>('test-grid-sheet'),
              width: 480,
              height: 480,
            ),
            playheadExtent: playheadExtent,
            playhead: const SizedBox(
              key: ValueKey<String>('test-playhead'),
              width: 200,
              height: 200,
            ),
            frameCellExtent: frameCellExtent,
            playbackFrameCount: frameCount,
            noriShiro: noriShiro,
            cutEndDrag: cutEndDrag,
            dragPreview: dragPreview,
          ),
        ),
      ),
    ),
  );
}
