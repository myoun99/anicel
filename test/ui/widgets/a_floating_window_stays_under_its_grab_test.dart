import 'package:anicel/src/ui/widgets/app_window.dart';
import 'package:anicel/src/ui/widgets/floating_app_window.dart';
import 'package:anicel/src/ui/widgets/over_the_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// F-733 (유저 2026-12-20): 「브러시 라이브러리의 브러시 상세창같은 이동가능
/// 팝업창, 이동시키려해도 커서대로 안따라옴. 커서보다 적게 움직이는거같은느낌.
/// 렉…」 — a window taken by its title bar keeps the spot it was taken by
/// under the hand, however many moves come in a frame, and is built and
/// painted once however far it goes.
void main() {
  const screen = Size(1000, 800);
  const size = Size(300, 200);
  final window = find.byKey(const ValueKey<String>('window'));
  final title = find.byKey(const ValueKey<String>('app-window-title-drag'));

  late int built;
  late int painted;
  late OverlayPortalController controller;

  Future<ValueNotifier<Offset?>> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(screen);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    built = 0;
    painted = 0;
    final at = ValueNotifier<Offset?>(null);
    addTearDown(at.dispose);
    controller = OverlayPortalController();
    await tester.pumpWidget(
      MaterialApp(
        home: FloatingAppWindow(
          controller: controller,
          at: at,
          size: size,
          window: (context, size, titleGrip) {
            built += 1;
            // What else wants the press: alone, the grip has it at the
            // press, and no pixel is left to lose while it waits for it.
            return GestureDetector(
              onTap: () {},
              child: AppWindow(
                windowKey: const ValueKey<String>('window'),
                title: 'Window',
                titleGrip: titleGrip,
                width: size.width,
                height: size.height,
                // As the brush's window: a scrolled body is painted apart
                // by its own view.
                scrollBody: false,
                body: CustomPaint(painter: _Counts(() => painted += 1)),
              ),
            );
          },
          // A page that takes a press wherever it is, as the app's does.
          child: const ColoredBox(
            color: Colors.black,
            child: SizedBox.expand(),
          ),
        ),
      ),
    );
    controller.show();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(window), const Offset(350, 300));
    return at;
  }

  testWidgets('it stands over the page where its box is and nowhere else, as '
      'long as it is up', (tester) async {
    await open(tester);
    expect(OverThePage.at(tester.getCenter(window)), isTrue);
    expect(OverThePage.at(const Offset(10, 10)), isFalse);
    controller.hide();
    await tester.pumpAndSettle();
    expect(OverThePage.at(const Offset(500, 400)), isFalse);
  });

  for (final kind in [
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.touch,
  ]) {
    testWidgets('🚨every move of a frame moves it, from the first pixel — '
        '${kind.name}', (tester) async {
      await open(tester);
      final stood = tester.getTopLeft(window);
      final hand = await tester.startGesture(
        tester.getCenter(title),
        kind: kind,
      );
      var gone = Offset.zero;
      for (final by in const [
        [Offset(1, 0), Offset(3, 2), Offset(9, 5), Offset(20, -4)],
        [Offset(-40, 11)],
        [Offset(-7, 7), Offset(-7, 7), Offset(-7, 7)],
      ]) {
        for (final one in by) {
          await hand.moveBy(one);
          gone += one;
        }
        await tester.pump();
        expect(tester.getTopLeft(window), stood + gone);
      }
      await hand.up();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(window), stood + gone);
    });
  }

  testWidgets('🚨past the screen\'s edge it waits there, till the hand is '
      'back over the spot it took', (tester) async {
    await open(tester);
    final stood = tester.getTopLeft(window);
    final hand = await tester.startGesture(
      tester.getCenter(title),
      kind: PointerDeviceKind.mouse,
    );
    // 350 to the left edge and 300 to the top: 100 and 50 past them.
    await hand.moveBy(const Offset(-450, -350));
    await tester.pump();
    expect(tester.getTopLeft(window), Offset.zero);
    await hand.moveBy(const Offset(60, 20));
    await tester.pump();
    expect(tester.getTopLeft(window), Offset.zero, reason: 'still past both');
    await hand.moveBy(const Offset(10, 40));
    await tester.pump();
    expect(
      tester.getTopLeft(window),
      const Offset(0, 10),
      reason: 'back over the top edge, not yet the left',
    );
    await hand.moveBy(const Offset(380, 290));
    await tester.pump();
    expect(tester.getTopLeft(window), stood, reason: 'back where it took it');

    // The far edges, and let go past them: the next hand owes nothing.
    await hand.moveBy(const Offset(900, 900));
    await hand.up();
    await tester.pump();
    final corner = Offset(
      screen.width - size.width,
      screen.height - size.height,
    );
    expect(tester.getTopLeft(window), corner);
    final next = await tester.startGesture(
      tester.getCenter(title),
      kind: PointerDeviceKind.mouse,
    );
    await next.moveBy(const Offset(-30, -20));
    await tester.pump();
    expect(tester.getTopLeft(window), corner - const Offset(30, 20));
    await next.up();
    await tester.pumpAndSettle();
  });

  testWidgets('🚨a move lays the window elsewhere: nothing of it is built or '
      'painted again', (tester) async {
    final at = await open(tester);
    final onceOpen = (built, painted);
    expect(built, greaterThan(0), reason: 'premise: it is counted');
    expect(painted, greaterThan(0), reason: 'premise: it is counted');
    final hand = await tester.startGesture(
      tester.getCenter(title),
      kind: PointerDeviceKind.mouse,
    );
    for (var step = 0; step < 6; step += 1) {
      await hand.moveBy(const Offset(10, 5));
      await tester.pump();
    }
    await hand.up();
    await tester.pumpAndSettle();
    expect(at.value, const Offset(410, 330), reason: 'premise: it moved');
    expect((built, painted), onceOpen);
  });
}

class _Counts extends CustomPainter {
  _Counts(this.told);

  final VoidCallback told;

  @override
  void paint(Canvas canvas, Size size) => told();

  @override
  bool shouldRepaint(_Counts oldDelegate) => true;
}
