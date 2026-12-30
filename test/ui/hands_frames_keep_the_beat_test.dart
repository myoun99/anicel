import 'dart:async' show scheduleMicrotask;

import 'package:anicel/src/ui/hands_frames_keep_the_beat.dart';
import 'package:anicel/src/ui/look_only_frames.dart';
import 'package:anicel/src/ui/ui_scale_binding.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app's law on the test's binding, the frames drawn counted under it.
class _Binding extends _CountsDrawnFrames
    with LookOnlyFrames, HandsFramesKeepTheBeat {}

class _CountsDrawnFrames extends AutomatedTestWidgetsFlutterBinding {
  int drawnFrames = 0;

  @override
  void drawFrame() {
    drawnFrames += 1;
    super.drawFrame();
  }
}

/// Card a-camera-drag-skips-beats-on-the-mac (2026-12-31): a hand's drag
/// asked for each frame as its move came, and the Mac's screen signal, that
/// stops at a beat nothing was asked for, skipped the beat after.
void main() {
  final binding = _Binding();
  const vsync = Duration(microseconds: 16667);

  /// A box a pointer pressed on it writes [shown] from, and all at rest.
  Future<TestGesture> pressOn(
    WidgetTester tester,
    ValueNotifier<double> shown, {
    required bool draws,
  }) async {
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerMove: draws ? (move) => shown.value = move.position.dx : null,
          child: ValueListenableBuilder<double>(
            valueListenable: shown,
            builder: (context, value, child) => Text('$value'),
          ),
        ),
      ),
    );
    final hand = await tester.startGesture(const Offset(20, 20));
    addTearDown(hand.removePointer);
    for (var beat = 0; beat < 6; beat += 1) {
      await tester.pump(vsync);
    }
    expect(binding.hasScheduledFrame, isFalse, reason: '⛔premise: at rest');
    return hand;
  }

  testWidgets('🚨the next beat is asked for as a frame of a hand\'s move ends, '
      'ahead of the next move', (tester) async {
    final hand = await pressOn(tester, ValueNotifier(0), draws: true);
    final drawn = binding.drawnFrames;
    for (var move = 1; move <= 5; move += 1) {
      await hand.moveTo(Offset(20.0 + move, 20));
      await tester.pump(vsync);
      expect(binding.hasScheduledFrame, isTrue, reason: 'move $move');
      expect(binding.drawnFrames, drawn + move);
    }
  });

  testWidgets('a beat no move came in is not drawn, and the hand resting '
      'they end', (tester) async {
    final shown = ValueNotifier<double>(0);
    final hand = await pressOn(tester, shown, draws: true);
    await hand.moveTo(const Offset(40, 20));
    await tester.pump(vsync);
    final drawn = binding.drawnFrames;
    for (var beat = 1; beat <= HandsFramesKeepTheBeat.beatsKept; beat += 1) {
      expect(binding.hasScheduledFrame, isTrue, reason: 'beat $beat');
      await tester.pump(vsync);
    }
    expect(binding.hasScheduledFrame, isFalse);
    expect(binding.drawnFrames, drawn);
  });

  /// The timers a frame in a free beat is begun and drawn by.
  Future<void> withinTheBeat(WidgetTester tester) =>
      tester.binding.delayed(Duration.zero);

  testWidgets('🚨a move just after a beat that found none is drawn at once, '
      'and the beat after is asked for as any', (tester) async {
    final shown = ValueNotifier<double>(0);
    final hand = await pressOn(tester, shown, draws: true);
    await hand.moveTo(const Offset(40, 20));
    await tester.pump(vsync);
    await tester.pump(vsync);
    final drawn = binding.drawnFrames;
    final at = binding.currentSystemFrameTimeStamp;

    await hand.moveTo(const Offset(41, 20));
    await hand.moveTo(const Offset(42, 20));
    await withinTheBeat(tester);

    expect(binding.drawnFrames, drawn + 1);
    expect(find.text('42.0'), findsOneWidget);
    expect(binding.currentSystemFrameTimeStamp, at, reason: 'the same beat');
    expect(binding.hasScheduledFrame, isTrue);

    // One picture a beat: the next move waits for its own.
    await hand.moveTo(const Offset(43, 20));
    await withinTheBeat(tester);
    expect(binding.drawnFrames, drawn + 1);
    await tester.pump(vsync);
    expect(binding.drawnFrames, drawn + 2);
    expect(find.text('43.0'), findsOneWidget);
  });

  testWidgets('a beat that comes before a free beat\'s frame is begun, or '
      'between its two halves, draws it once', (tester) async {
    final shown = ValueNotifier<double>(0);
    final hand = await pressOn(tester, shown, draws: true);
    await hand.moveTo(const Offset(40, 20));
    await tester.pump(vsync);
    await tester.pump(vsync);
    var drawn = binding.drawnFrames;

    await hand.moveTo(const Offset(41, 20));
    binding
      ..handleBeginFrame(vsync * 90)
      ..handleDrawFrame();
    expect(binding.drawnFrames, drawn + 1);
    await withinTheBeat(tester);
    expect(binding.drawnFrames, drawn + 1);
    // Nor is one of the beats kept for it.
    for (var beat = 1; beat <= HandsFramesKeepTheBeat.beatsKept; beat += 1) {
      expect(binding.hasScheduledFrame, isTrue, reason: 'beat $beat');
      await tester.pump(vsync);
    }

    drawn = binding.drawnFrames;
    await hand.moveTo(const Offset(42, 20));
    // Behind its beginning, ahead of its drawing.
    binding.scheduleFrameCallback(
      (_) => scheduleMicrotask(
        () => binding
          ..handleBeginFrame(vsync * 92)
          ..handleDrawFrame(),
      ),
      scheduleNewFrame: false,
    );
    await withinTheBeat(tester);
    expect(binding.drawnFrames, drawn + 1);
    expect(find.text('42.0'), findsOneWidget);
  });

  testWidgets('of two moves in a free beat one frame is begun: a third that '
      'comes behind it waits for its own', (tester) async {
    final shown = ValueNotifier<double>(0);
    final hand = await pressOn(tester, shown, draws: true);
    await hand.moveTo(const Offset(40, 20));
    await tester.pump(vsync);
    await tester.pump(vsync);
    // Each asks for a frame, as each of a page's layers does.
    void asks(PointerEvent _) => binding.scheduleFrame();
    binding.pointerRouter.addGlobalRoute(asks);
    addTearDown(() => binding.pointerRouter.removeGlobalRoute(asks));
    final drawn = binding.drawnFrames;

    await hand.moveTo(const Offset(41, 20));
    await hand.moveTo(const Offset(42, 20));
    binding.scheduleFrameCallback(
      (_) => binding.addPostFrameCallback(
        (_) => scheduleMicrotask(() => hand.moveTo(const Offset(43, 20))),
      ),
      scheduleNewFrame: false,
    );
    await withinTheBeat(tester);
    expect(shown.value, 43, reason: '⛔premise: the third came');
    expect(binding.drawnFrames, drawn + 1);
  });

  testWidgets('a move that only has something looked for leaves the beat '
      'free', (tester) async {
    final shown = ValueNotifier<double>(0);
    final hand = await pressOn(tester, shown, draws: false);
    void looks(PointerEvent event) {
      if (event.position.dx == 41) {
        binding.askingOnlyToLook(binding.scheduleFrame);
      } else {
        shown.value = event.position.dx;
      }
    }

    binding.pointerRouter.addGlobalRoute(looks);
    addTearDown(() => binding.pointerRouter.removeGlobalRoute(looks));
    await hand.moveTo(const Offset(40, 20));
    await tester.pump(vsync);
    await tester.pump(vsync);
    final drawn = binding.drawnFrames;

    await hand.moveTo(const Offset(41, 20));
    await withinTheBeat(tester);
    expect(binding.drawnFrames, drawn);
    await hand.moveTo(const Offset(42, 20));
    await withinTheBeat(tester);
    expect(binding.drawnFrames, drawn + 1);
    expect(find.text('42.0'), findsOneWidget);
  });

  testWidgets('⛔a move no frame is drawn for asks for none: a stroke beneath '
      'the window', (tester) async {
    final hand = await pressOn(tester, ValueNotifier(0), draws: false);
    for (var move = 1; move <= 5; move += 1) {
      await hand.moveTo(Offset(20.0 + move, 20));
      expect(binding.hasScheduledFrame, isFalse, reason: 'move $move');
    }
    // Nor a frame something looks in, as a stroke's steps do.
    await hand.moveTo(const Offset(30, 20));
    binding.askingOnlyToLook(binding.scheduleFrame);
    await tester.pump(vsync);
    expect(binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a frame no hand moved for asks for no other', (tester) async {
    final shown = ValueNotifier<double>(0);
    await pressOn(tester, shown, draws: true);
    // The first is drawn after the press.
    shown.value = 6;
    for (var beat = 0; beat <= HandsFramesKeepTheBeat.beatsKept; beat += 1) {
      await tester.pump(vsync);
    }
    expect(binding.hasScheduledFrame, isFalse, reason: '⛔premise: at rest');
    shown.value = 7;
    await tester.pump(vsync);
    expect(find.text('7.0'), findsOneWidget);
    expect(binding.hasScheduledFrame, isFalse);
  });

  test('the app is bound with it', () {
    expect(<AnicelBinding>[], isA<List<HandsFramesKeepTheBeat>>());
  });
}
