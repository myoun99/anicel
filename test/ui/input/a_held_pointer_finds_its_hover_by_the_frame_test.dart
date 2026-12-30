import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/input/held_hover_by_the_frame.dart';
import 'package:anicel/src/ui/ui_scale_binding.dart' show AnicelBinding;

/// WHAT A POINTER HELD DOWN IS OVER IS FOUND ONCE A FRAME, NOT AT EACH OF ITS
/// POINTS ([HeldHoverByTheFrame], card a-strokes-steps-are-made-off-the-
/// screens-thread): a pen says 240 a second, and each had the whole window
/// hit again on the thread that draws its line.
void main() {
  final binding = _Binding();

  /// Two boxes side by side that write down who enters and leaves them, the
  /// first what it is pressed and moved by too.
  Future<List<String>> pump(WidgetTester tester) async {
    final heard = <String>[];
    Widget box(String name) => MouseRegion(
      onEnter: (event) => heard.add('$name entered ${event.position.dx}'),
      onExit: (_) => heard.add('$name left'),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerMove: (event) => heard.add('$name move ${event.position.dx}'),
        onPointerUp: (_) => heard.add('$name up'),
        onPointerCancel: (_) => heard.add('$name cancel'),
        child: const SizedBox(width: 100, height: 100),
      ),
    );
    await tester.pumpWidget(
      Align(
        alignment: Alignment.topLeft,
        child: Row(
          textDirection: TextDirection.ltr,
          mainAxisSize: MainAxisSize.min,
          children: [box('one'), box('two')],
        ),
      ),
    );
    return heard;
  }

  /// Draws one, asked for: nothing here asks for any.
  Future<void> aFrame(WidgetTester tester) {
    tester.binding.scheduleFrame();
    return tester.pump();
  }

  Future<TestGesture> pressed(
    WidgetTester tester,
    PointerDeviceKind kind,
    List<String> heard,
  ) async {
    final hand = await tester.createGesture(kind: kind);
    await hand.addPointer(location: const Offset(50, 50));
    await hand.down(const Offset(50, 50));
    await tester.pump();
    heard.clear();
    binding.looks = 0;
    return hand;
  }

  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.stylus]) {
    group('a ${kind.name}', () {
      testWidgets('held down is looked for at the frame alone, where its '
          'newest move is', (tester) async {
        final heard = await pump(tester);
        final hand = await pressed(tester, kind, heard);
        addTearDown(hand.removePointer);

        await hand.moveTo(const Offset(80, 50));
        await hand.moveTo(const Offset(130, 50));
        await hand.moveTo(const Offset(160, 50));
        expect(
          heard,
          ['one move 80.0', 'one move 130.0', 'one move 160.0'],
          reason: 'what was pressed hears each move as it comes',
        );
        expect(binding.looks, 0, reason: 'and nothing is looked for');

        await tester.pump();
        expect(binding.looks, 0, reason: 'nor while no frame is asked for');

        await aFrame(tester);
        expect(heard.skip(3), ['one left', 'two entered 160.0']);

        final withAMove = binding.looks;
        binding.looks = 0;
        await aFrame(tester);
        expect(
          binding.looks,
          withAMove - 1,
          reason: 'a move is looked for once, not at every frame after',
        );
      });

      testWidgets('let go, or gone, is no longer where it was held', (
        tester,
      ) async {
        final heard = await pump(tester);
        final hand = await pressed(tester, kind, heard);

        await hand.moveTo(const Offset(150, 50));
        await hand.up();
        await hand.moveTo(const Offset(60, 50));
        await aFrame(tester);
        expect(
          heard,
          ['one move 150.0', 'one up'],
          reason: 'it hovers the box it came back to, and never was told '
              'onto the other',
        );

        await hand.down(const Offset(60, 50));
        await hand.moveTo(const Offset(150, 50));
        await hand.removePointer();
        heard.clear();
        await aFrame(tester);
        expect(heard, isEmpty, reason: 'a pointer gone enters nothing');
      });

      testWidgets('that hovers is told at once', (tester) async {
        final heard = await pump(tester);
        final hand = await tester.createGesture(kind: kind);
        addTearDown(hand.removePointer);
        await hand.addPointer(location: const Offset(50, 50));
        await hand.moveTo(const Offset(150, 50));
        expect(heard, ['one entered 50.0', 'one left', 'two entered 150.0']);
      });

      testWidgets('held beside another keeps neither from its own, a cancel '
          'too', (tester) async {
        final heard = await pump(tester);
        final hand = await pressed(tester, kind, heard);
        addTearDown(hand.removePointer);
        final finger = await tester.startGesture(const Offset(150, 50));

        await hand.moveTo(const Offset(90, 50));
        await finger.moveTo(const Offset(170, 50));
        await finger.cancel();
        await hand.cancel();
        expect(heard, [
          'one move 90.0',
          'two move 170.0',
          'two cancel',
          'one cancel',
        ]);
      });
    });
  }

  test("the app's own binding finds them so", () {
    expect(<AnicelBinding>[], isA<List<HeldHoverByTheFrame>>());
  });
}

/// The test binding wearing the production mixin (`AnicelBinding`), counting
/// how many times the window is hit.
class _Binding extends AutomatedTestWidgetsFlutterBinding
    with HeldHoverByTheFrame {
  int looks = 0;

  @override
  void hitTestInView(HitTestResult result, Offset position, int viewId) {
    looks += 1;
    super.hitTestInView(result, position, viewId);
  }
}
