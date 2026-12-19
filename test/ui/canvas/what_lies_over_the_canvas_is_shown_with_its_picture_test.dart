import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/canvas/shown_with_the_picture.dart';

/// 🗣️D7-2-Q4 (유저 2026-12-19): 「눈금자가 캔버스를 따라간다」 — what Flutter
/// lays over the canvas by the frame stood on keeps showing what it showed
/// last while the canvas's picture of that frame is on its way
/// ([ShownWithThePicture]), read off the screen.
void main() {
  const left = Offset(10, 10);
  const right = Offset(30, 10);
  const red = Color(0xFFFF0000);
  const blue = Color(0xFF0000FF);
  final screen = GlobalKey();

  /// The colour the screen shows at [at].
  Future<Color> shownAt(WidgetTester tester, Offset at) async {
    final boundary =
        screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData();
      image.dispose();
      return data!;
    });
    final texel = (at.dy.toInt() * 40 + at.dx.toInt()) * 4;
    return Color.fromARGB(
      bytes!.getUint8(texel + 3),
      bytes.getUint8(texel),
      bytes.getUint8(texel + 1),
      bytes.getUint8(texel + 2),
    );
  }

  /// [lies] over a canvas that [waits].
  Widget over(ValueListenable<bool> waits, Widget lies) => Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(
        key: screen,
        child: SizedBox(
          width: 40,
          height: 20,
          child: ShownWithThePicture(waits: waits, child: lies),
        ),
      ),
    ),
  );

  /// Two marks of [colour] over a canvas that [waits]: one painted in the
  /// overlay's own layer, one in a layer of its own under it — which paints
  /// itself, whatever is asked above it.
  Widget marks(Color colour, ValueListenable<bool> waits) => over(
    waits,
    Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: ColoredBox(color: colour)),
        Expanded(child: RepaintBoundary(child: ColoredBox(color: colour))),
      ],
    ),
  );

  testWidgets('it shows what it showed while the picture is on its way, and '
      'what it has become in the frame the wait ends', (tester) async {
    final waits = ValueNotifier(false);
    addTearDown(waits.dispose);
    await tester.pumpWidget(marks(red, waits));
    expect(await shownAt(tester, left), red, reason: '⛔premise');
    expect(await shownAt(tester, right), red, reason: '⛔premise');

    waits.value = true;
    await tester.pumpWidget(marks(blue, waits));
    expect(await shownAt(tester, left), red);
    expect(
      await shownAt(tester, right),
      red,
      reason: 'a layer of its own under it is held with the rest',
    );
    // Held for as long as the wait is, not for the frame after it.
    await tester.pumpWidget(marks(const Color(0xFF00FF00), waits));
    await tester.pumpWidget(marks(blue, waits));
    expect(await shownAt(tester, left), red);
    expect(await shownAt(tester, right), red);

    waits.value = false;
    await tester.pump();
    expect(await shownAt(tester, left), blue);
    expect(await shownAt(tester, right), blue);
  });

  testWidgets('what comes while the picture is on its way, with nothing of '
      'it shown yet, is shown as it is', (tester) async {
    final waits = ValueNotifier(true);
    addTearDown(waits.dispose);

    await tester.pumpWidget(marks(blue, waits));

    expect(await shownAt(tester, left), blue);
    expect(await shownAt(tester, right), blue);

    await tester.pumpWidget(marks(red, waits));
    expect(await shownAt(tester, left), blue, reason: 'shown, it is held');
    expect(await shownAt(tester, right), blue, reason: 'shown, it is held');
  });

  testWidgets('what went while the picture was on its way is gone in the '
      'frame the wait ends', (tester) async {
    final waits = ValueNotifier(false);
    addTearDown(waits.dispose);
    await tester.pumpWidget(marks(red, waits));
    waits.value = true;
    await tester.pumpWidget(over(waits, const SizedBox.expand()));
    expect(await shownAt(tester, left), red, reason: '⛔premise: held');

    waits.value = false;
    await tester.pump();

    expect(await shownAt(tester, left), const Color(0x00000000));
    expect(await shownAt(tester, right), const Color(0x00000000));
  });

  testWidgets('a wait that ends asks the app for the frame that shows it', (
    tester,
  ) async {
    final waits = ValueNotifier(true);
    addTearDown(waits.dispose);
    await tester.pumpWidget(marks(red, waits));
    expect(tester.binding.hasScheduledFrame, isFalse, reason: '⛔premise');

    waits.value = false;

    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('another canvas to wait for is heard in the place of the one '
      'before', (tester) async {
    final first = ValueNotifier(false);
    final second = ValueNotifier(false);
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await tester.pumpWidget(marks(red, first));
    await tester.pumpWidget(marks(red, second));

    second.value = true;
    await tester.pumpWidget(marks(blue, second));
    expect(await shownAt(tester, left), red);

    second.value = false;
    await tester.pump();
    expect(await shownAt(tester, left), blue);
  });
}
