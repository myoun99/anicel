import 'package:anicel/src/ui/timeline/axis_turn.dart'
    show offsetAlong, sizedAlong;
import 'package:anicel/src/ui/timeline/timeline_frame_scrub.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🚨THE SCRUB IS ONE OBJECT, AND THE AXIS IS ITS ONLY TURN.
///
/// The timeline's ruler runs the frame axis across the top and the X-sheet's
/// rail runs it down the side. They used to be two collaborators with the
/// same six members, one spelled with `.dx` and `size.width` and the other
/// with `.dy` and `size.height` — and the two drifted apart exactly once
/// already (R10 R6's press rule reached the rail and not the ruler).
///
/// So this asks the SAME question of both axes and demands the transposed
/// answer: the same distance along the strip picks the same frame, and the
/// same edge lands the same pan.
void main() {
  const cellExtent = 24.0;
  const stripExtent = 400.0;

  /// A strip that scrolls along [axis], its viewport carrying [key].
  Widget strip(Axis axis, GlobalKey key, ScrollController controller) {
    return SizedBox(
      width: stripExtent,
      height: stripExtent,
      child: SingleChildScrollView(
        key: key,
        scrollDirection: axis,
        controller: controller,
        child: sizedAlong(
          axis,
          along: stripExtent * 10,
          across: stripExtent,
        ),
      ),
    );
  }

  /// The pointer position that is [along] the strip whose box is [key].
  Offset alongPoint(WidgetTester tester, GlobalKey key, Axis axis) =>
      tester.getTopLeft(find.byKey(key));

  /// A drag's update of a hand that came to [at] by a step along [axis].
  DragUpdateDetails stepTo(Offset at, Axis axis) => DragUpdateDetails(
    globalPosition: at,
    delta: offsetAlong(axis, along: 1, across: 0),
  );

  group('the two axes answer alike', () {
    late Map<Axis, GlobalKey> keys;
    late Map<Axis, ScrollController> controllers;
    late Map<Axis, List<int>> picked;
    late Map<Axis, TimelineFrameScrub> scrubs;

    /// Both strips, each grown a runway past its end by a drag where
    /// [grows] (the timeline's axes), none where not (the export list's).
    Future<void> pumpStrips(WidgetTester tester, {bool grows = true}) async {
      keys = {Axis.horizontal: GlobalKey(), Axis.vertical: GlobalKey()};
      controllers = {
        Axis.horizontal: ScrollController(),
        Axis.vertical: ScrollController(),
      };
      picked = {Axis.horizontal: <int>[], Axis.vertical: <int>[]};
      // These controllers, not the ones a second pump makes.
      final made = controllers;
      addTearDown(() {
        for (final controller in made.values) {
          controller.dispose();
        }
      });

      await tester.binding.setSurfaceSize(const Size(1000, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                for (final axis in Axis.values)
                  strip(axis, keys[axis]!, controllers[axis]!),
              ],
            ),
          ),
        ),
      );

      scrubs = {
        for (final axis in Axis.values)
          axis: TimelineFrameScrub(
            axis: axis,
            viewportKey: keys[axis]!,
            controller: controllers[axis]!,
            sinks: () => (
              selected: picked[axis]!.add,
              scrubbed: null,
              ended: null,
              pressed: null,
            ),
            frameCellExtent: () => cellExtent,
            renderedFrameCount: () => 1000,
            scrolledFrameOffset: () => 0,
            runway: grows ? (hold: () {}, letGo: () {}) : null,
            hoverMoves: controllers[axis]!,
          ),
      };
    }

    testWidgets('the same distance ALONG the strip picks the same frame', (
      tester,
    ) async {
      await pumpStrips(tester);

      for (final along in [40.0, 100.0, 216.0, 300.0]) {
        for (final axis in Axis.values) {
          final origin = alongPoint(tester, keys[axis]!, axis);
          scrubs[axis]!.pressAt(
            origin + offsetAlong(axis, along: along, across: 8),
          );
        }
      }

      expect(picked[Axis.horizontal], [1, 4, 9, 12]);
      expect(
        picked[Axis.vertical],
        picked[Axis.horizontal],
        reason: 'the transposed input must give the transposed answer',
      );
    });

    testWidgets('a PRESS in the edge band pans neither axis, and a DRAG '
        'there pans both by the same amount', (tester) async {
      await pumpStrips(tester);

      // R10 R6: landing near an end is not a push toward it.
      for (final axis in Axis.values) {
        final origin = alongPoint(tester, keys[axis]!, axis);
        scrubs[axis]!.pressAt(
          origin + offsetAlong(axis, along: stripExtent - 2, across: 8),
        );
      }
      for (final axis in Axis.values) {
        expect(
          controllers[axis]!.offset,
          0,
          reason: '$axis pressed, not pushed',
        );
      }

      for (final axis in Axis.values) {
        final origin = alongPoint(tester, keys[axis]!, axis);
        scrubs[axis]!.dragTo(
          stepTo(
            origin + offsetAlong(axis, along: stripExtent - 2, across: 8),
            axis,
          ),
        );
      }
      expect(controllers[Axis.horizontal]!.offset, greaterThan(0));
      expect(
        controllers[Axis.vertical]!.offset,
        controllers[Axis.horizontal]!.offset,
        reason: 'one edge band, one delta, both axes',
      );
    });

    testWidgets('a drag at the far edge of a strip that grows reaches past '
        'its end (UI-R12 #16); of one that does not, it pans to its end and '
        'no further (F-688)', (tester) async {
      for (final grows in [true, false]) {
        await pumpStrips(tester, grows: grows);
        for (final axis in Axis.values) {
          final controller = controllers[axis]!;
          final end = controller.position.maxScrollExtent;
          controller.jumpTo(end - 1);
          await tester.pump();
          final origin = alongPoint(tester, keys[axis]!, axis);
          scrubs[axis]!.dragTo(
            stepTo(
              origin + offsetAlong(axis, along: stripExtent - 2, across: 8),
              axis,
            ),
          );
          if (grows) {
            expect(controller.offset, greaterThan(end), reason: '$axis');
          } else {
            expect(controller.offset, end, reason: '$axis');
          }
        }
      }
    });

    testWidgets('a scrub reports a frame once per gesture until it moves on', (
      tester,
    ) async {
      await pumpStrips(tester);

      for (final axis in Axis.values) {
        final origin = alongPoint(tester, keys[axis]!, axis);
        Offset at(double along) =>
            origin + offsetAlong(axis, along: along, across: 8);
        scrubs[axis]!
          ..pressAt(at(100))
          ..dragTo(stepTo(at(104), axis))
          ..dragTo(stepTo(at(130), axis))
          ..resetTracking()
          ..dragTo(stepTo(at(130), axis));
      }

      for (final axis in Axis.values) {
        expect(picked[axis], [
          4,
          5,
          5,
        ], reason: 'the dedupe is the law, on both axes ($axis)');
      }
    });
  });
}
