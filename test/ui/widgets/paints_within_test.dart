import 'dart:typed_data';

import 'package:anicel/src/ui/widgets/paints_within.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const box = Rect.fromLTRB(10.3, 20.4, 40.6, 50.2);

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Rect within = box,
  }) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          child: SizedBox(
            width: 100,
            height: 100,
            child: PaintsWithin(box: within, child: child),
          ),
        ),
      ),
    ),
  );

  Future<ByteData> shot(WidgetTester tester) async {
    final page = tester
        .renderObject<RenderRepaintBoundary>(
          find.byType(RepaintBoundary).first,
        )
        .debugLayer! as OffsetLayer;
    return (await tester.runAsync(() async {
      final image = await page.toImage(const Rect.fromLTWH(0, 0, 100, 100));
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!;
    }))!;
  }

  testWidgets('its layer reaches its box and no more, the pixels its edges '
      'run through whole', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // What paints to the box's very edges, half a pixel in them.
    const red = ColoredBox(color: Color(0xFFFF0000));
    final inBox = Stack(
      children: [Positioned.fromRect(rect: box, child: red)],
    );
    await pump(tester, inBox, within: const Rect.fromLTWH(0, 0, 100, 100));
    final free = await shot(tester);
    await pump(tester, inBox);
    expect(
      (await shot(tester)).buffer.asUint8List(),
      orderedEquals(free.buffer.asUint8List()),
    );

    await pump(tester, red);
    final cut = await shot(tester);
    bool paintedAt(int x, int y) => cut.getUint8((y * 100 + x) * 4 + 3) != 0;
    expect([paintedAt(10, 20), paintedAt(40, 50)], [true, true]);
    expect([paintedAt(7, 30), paintedAt(43, 30)], [false, false]);
    expect([paintedAt(20, 17), paintedAt(20, 53)], [false, false]);

    // Its picture says so to whoever asks what it may reach, and its box.
    final its = tester.renderObject<RenderPaintsWithin>(
      find.byType(PaintsWithin),
    );
    final clip =
        (its.debugLayer! as OffsetLayer).firstChild! as ClipRectLayer;
    expect(its.describeApproximatePaintClip(its.child!), clip.clipRect);
    final picture = clip.firstChild! as PictureLayer;
    expect(picture.canvasBounds, clip.clipRect);
    expect(clip.clipRect, box.inflate(1));
  });

  testWidgets('a box that moved is painted where it is now', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const red = ColoredBox(color: Color(0xFFFF0000));
    await pump(tester, red);
    await pump(tester, red, within: box.translate(40, 0));
    final bytes = await shot(tester);
    bool paintedAt(int x, int y) => bytes.getUint8((y * 100 + x) * 4 + 3) != 0;
    expect([paintedAt(25, 30), paintedAt(65, 30)], [false, true]);
    await pump(tester, red, within: Rect.zero);
    expect((await shot(tester)).getUint8((30 * 100 + 65) * 4 + 3), 0);
  });

  testWidgets('a press past the box is heard', (tester) async {
    var pressed = 0;
    await pump(
      tester,
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => pressed += 1,
      ),
    );
    await tester.tapAt(const Offset(80, 80));
    expect(pressed, 1);
  });
}
