import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/canvas/frame_on_canvas.dart';
import 'package:anicel/src/ui/canvas/shown_with_the_picture.dart';

/// A notifier that says whether anyone hears it.
final class _Heard extends ValueNotifier<StandShown> {
  _Heard(super.value);

  bool get isHeard => hasListeners;
}

/// 🗣️D7-2-Q4 (유저 2026-12-19): 「눈금자가 캔버스를 따라간다」, and F-728
/// (12-20): 「그림은 오히려 바로 바뀌는데 사각형 ui가 안맞음」 — what Flutter
/// lays over the canvas by the frame stood on is shown as it was laid for
/// the frame whose picture is up ([ShownWithThePicture]), read off the
/// screen.
void main() {
  const left = Offset(10, 10);
  const right = Offset(30, 10);
  const red = Color(0xFFFF0000);
  const green = Color(0xFF00FF00);
  const blue = Color(0xFF0000FF);
  final screen = GlobalKey();

  /// The playhead's stands, in the order it comes to them.
  final [first, second, third, fourth] = List.generate(4, (_) => Object());

  ValueNotifier<StandShown> shownFor(Object stands, {required Object up}) {
    final shown = ValueNotifier<StandShown>((stands: stands, up: up));
    addTearDown(shown.dispose);
    return shown;
  }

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

  /// Both marks ([marks]) show [colour].
  Future<void> bothShow(
    WidgetTester tester,
    Color colour, {
    String? reason,
  }) async {
    expect(await shownAt(tester, left), colour, reason: reason);
    expect(
      await shownAt(tester, right),
      colour,
      reason: '${reason ?? ''} — a layer of its own under it, with the rest',
    );
  }

  /// [lies] over a canvas whose picture is up for what is [shown].
  Widget over(ValueListenable<StandShown> shown, Widget lies) =>
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: screen,
            child: SizedBox(
              width: 40,
              height: 20,
              child: ShownWithThePicture(shown: shown, child: lies),
            ),
          ),
        ),
      );

  /// Two marks of [colour]: one painted in the overlay's own layer, one in
  /// a layer of its own under it — which paints itself, whatever is asked
  /// above it.
  Widget marks(Color colour, ValueListenable<StandShown> shown) => over(
    shown,
    Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: ColoredBox(color: colour)),
        Expanded(child: RepaintBoundary(child: ColoredBox(color: colour))),
      ],
    ),
  );

  int kept(WidgetTester tester) => tester
      .renderObject<RenderShownWithThePicture>(
        find.byType(ShownWithThePicture),
      )
      .debugKept;

  testWidgets('it shows what it showed while the picture is on its way, and '
      'what it has become in the frame the picture is up', (tester) async {
    final shown = shownFor(first, up: first);
    await tester.pumpWidget(marks(red, shown));
    await bothShow(tester, red, reason: '⛔premise');

    shown.value = (stands: second, up: first);
    await tester.pumpWidget(marks(blue, shown));
    await bothShow(tester, red);
    // For as long as it takes, not for the frame after it.
    await tester.pumpWidget(marks(green, shown));
    await tester.pumpWidget(marks(blue, shown));
    await bothShow(tester, red);

    shown.value = (stands: second, up: second);
    await tester.pump();
    await bothShow(tester, blue);
  });

  testWidgets('🚨under a hand that never stops it goes with each picture as '
      'it comes up', (tester) async {
    final shown = shownFor(first, up: first);
    await tester.pumpWidget(marks(red, shown));

    shown.value = (stands: second, up: first);
    await tester.pumpWidget(marks(green, shown));
    await bothShow(tester, red);

    shown.value = (stands: third, up: second);
    await tester.pumpWidget(marks(blue, shown));
    await bothShow(tester, green, reason: 'the picture of the second is up');

    shown.value = (stands: fourth, up: third);
    await tester.pumpWidget(marks(red, shown));
    await bothShow(tester, blue, reason: 'the picture of the third is up');

    shown.value = (stands: fourth, up: fourth);
    await tester.pump();
    await bothShow(tester, red);
    expect(kept(tester), 1, reason: 'no stand gone by is kept');
  });

  testWidgets('a frame passed over, its picture never up, is never shown', (
    tester,
  ) async {
    final shown = shownFor(first, up: first);
    await tester.pumpWidget(marks(red, shown));
    shown.value = (stands: second, up: first);
    await tester.pumpWidget(marks(green, shown));
    shown.value = (stands: third, up: first);
    await tester.pumpWidget(marks(blue, shown));
    await bothShow(tester, red);

    shown.value = (stands: third, up: third);
    await tester.pump();
    await bothShow(tester, blue);
    expect(kept(tester), 1);
  });

  testWidgets('what stays the same from one stand to the next is shown for '
      'both', (tester) async {
    final shown = shownFor(first, up: first);
    final same = marks(red, shown);
    await tester.pumpWidget(same);
    shown.value = (stands: second, up: first);
    await tester.pumpWidget(same);
    shown.value = (stands: third, up: second);
    await tester.pumpWidget(marks(blue, shown));

    await bothShow(tester, red, reason: 'the second was as the first');
    shown.value = (stands: third, up: third);
    await tester.pump();
    await bothShow(tester, blue);
  });

  testWidgets('what comes while the picture is on its way comes with it', (
    tester,
  ) async {
    const nothing = Color(0x00000000);
    final shown = shownFor(second, up: first);

    await tester.pumpWidget(marks(blue, shown));
    await bothShow(tester, nothing);
    shown.value = (stands: third, up: first);
    await tester.pumpWidget(marks(red, shown));
    await bothShow(tester, nothing);

    shown.value = (stands: third, up: second);
    await tester.pump();
    await bothShow(tester, blue);
    shown.value = (stands: third, up: third);
    await tester.pump();
    await bothShow(tester, red);
    expect(kept(tester), 1);
  });

  testWidgets('what went while the picture was on its way is gone in the '
      'frame the picture is up', (tester) async {
    final shown = shownFor(first, up: first);
    await tester.pumpWidget(marks(red, shown));
    shown.value = (stands: second, up: first);
    await tester.pumpWidget(over(shown, const SizedBox.expand()));
    expect(await shownAt(tester, left), red, reason: '⛔premise: held');

    shown.value = (stands: second, up: second);
    await tester.pump();

    expect(await shownAt(tester, left), const Color(0x00000000));
    expect(await shownAt(tester, right), const Color(0x00000000));
  });

  testWidgets('a picture that comes up asks the app for the frame that shows '
      'it', (tester) async {
    final shown = shownFor(second, up: first);
    await tester.pumpWidget(marks(red, shown));
    expect(tester.binding.hasScheduledFrame, isFalse, reason: '⛔premise');

    shown.value = (stands: second, up: second);

    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('another canvas to go with is heard in the place of the one '
      'before', (tester) async {
    final one = shownFor(first, up: first);
    final other = shownFor(first, up: first);
    await tester.pumpWidget(marks(red, one));
    await tester.pumpWidget(marks(red, other));

    other.value = (stands: second, up: first);
    await tester.pumpWidget(marks(blue, other));
    await bothShow(tester, red);

    other.value = (stands: second, up: second);
    await tester.pump();
    await bothShow(tester, blue);
  });

  testWidgets('a frame of the app\'s that changes nothing of it lays nothing '
      'of it again — standing, and while a picture is on its way', (
    tester,
  ) async {
    final shown = shownFor(first, up: first);
    Object? laid() {
      final layer = tester
          .renderObject(find.byType(ShownWithThePicture))
          .debugLayer!;
      // ignore: invalid_use_of_protected_member
      return layer.engineLayer;
    }

    final standing = marks(red, shown);
    await tester.pumpWidget(standing);
    final stood = laid();
    expect(stood, isNotNull);
    tester.binding.scheduleFrame();
    await tester.pump();
    expect(laid(), same(stood));

    shown.value = (stands: second, up: first);
    await tester.pumpWidget(marks(blue, shown));
    final waited = laid();
    tester.binding.scheduleFrame();
    await tester.pump();
    expect(laid(), same(waited));
  });

  testWidgets('taken down while a picture is on its way, it goes quietly', (
    tester,
  ) async {
    final shown = _Heard((stands: first, up: first));
    addTearDown(shown.dispose);
    await tester.pumpWidget(marks(red, shown));
    expect(shown.isHeard, isTrue, reason: '⛔premise');
    shown.value = (stands: second, up: first);
    await tester.pumpWidget(marks(blue, shown));

    await tester.pumpWidget(const SizedBox());
    expect(shown.isHeard, isFalse);
    shown.value = (stands: second, up: second);
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
