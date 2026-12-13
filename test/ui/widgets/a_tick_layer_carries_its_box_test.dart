// 🗣️a-tick-layer-can-be-made-without-its-box (관제 12-13): a tick's layer
// carries the box it paints in, and a region around it lays what is painted
// over it by that box. A tick of no size touches nothing, so what was
// painted over it went under it — the section bands under the timeline's
// rows (85914c92f, the-section-ui-vanishes-from-the-timeline-and-conte-
// panels). Each boundary laying a tick now tells it its box, from the first
// time it is laid and every time after.
import 'package:anicel/src/ui/widgets/live_sheet.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';
import 'package:anicel/src/ui/widgets/tick_layer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// A box of [box] laid by [boundary] around it, its size to change.
  Widget sized(ValueNotifier<Size> box, Widget Function(Widget) boundary) =>
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: ValueListenableBuilder<Size>(
            valueListenable: box,
            builder: (context, size, _) => SizedBox.fromSize(
              size: size,
              child: boundary(const ColoredBox(color: Color(0xFF3366CC))),
            ),
          ),
        ),
      );

  /// The tick the first boundary of type [T] lays, and that boundary's box.
  ({TickSceneLayer tick, Size box}) laid<T extends RenderBox>(
    WidgetTester tester,
  ) {
    late T boundary;
    void look(RenderObject node) {
      if (node is T) {
        boundary = node;
        return;
      }
      node.visitChildren(look);
    }

    tester.binding.renderViews.forEach(look);
    return (tick: boundary.debugLayer! as TickSceneLayer, box: boundary.size);
  }

  Future<void> holdsItsBoxAsItGrows<T extends RenderBox>(
    WidgetTester tester,
    Widget Function(Widget) boundary,
  ) async {
    final box = ValueNotifier(const Size(100, 50));
    addTearDown(box.dispose);
    await tester.pumpWidget(sized(box, boundary));
    final first = laid<T>(tester);
    expect(first.box, const Size(100, 50), reason: '⛔premise');
    expect(first.tick.size, first.box, reason: 'made with its box');

    box.value = const Size(160, 90);
    await tester.pump();
    final again = laid<T>(tester);
    expect(again.tick, same(first.tick), reason: '⛔premise: laid again');
    expect(again.box, const Size(160, 90), reason: '⛔premise');
    expect(again.tick.size, again.box, reason: 'told its box again');
  }

  testWidgets('a tick boundary lays its tick as large as itself, and tells '
      'it so again when it grows', (tester) async {
    await holdsItsBoxAsItGrows<RenderTickBoundary>(
      tester,
      (child) => TickLayer(child: child),
    );
  });

  testWidgets('a live sheet lays its two sheets as large as itself', (
    tester,
  ) async {
    final box = ValueNotifier(const Size(100, 50));
    addTearDown(box.dispose);
    await tester.pumpWidget(sized(box, (child) => LiveSheet(child: child)));
    List<Size> sheets() => [
      for (final tick in tester.layers.whereType<TickSceneLayer>()) tick.size,
    ];
    expect(sheets(), [const Size(100, 50), const Size(100, 50)]);

    box.value = const Size(160, 90);
    await tester.pump();
    expect(sheets(), [const Size(160, 90), const Size(160, 90)]);
  });

  testWidgets('a region inside a region does the same — the tick the outer '
      'lays what is painted over it by', (tester) async {
    await holdsItsBoxAsItGrows<RenderStillRaster>(
      tester,
      (child) => StillRaster(debugLabel: 'inner', child: child),
    );
  });
}
