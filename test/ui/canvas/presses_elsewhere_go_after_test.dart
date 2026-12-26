import 'dart:async';

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/canvas/presses_elsewhere_go_after.dart';
import 'package:anicel/src/ui/canvas/presses_wait_for_the_frame.dart';
import 'package:anicel/src/ui/playback/moves_wait_for_their_pictures.dart';

/// WHAT CAME FIRST GOES FIRST (card a-save-leaves-out-strokes-still-held-
/// and-says-nothing, 2026-12-26): the order the hand asked in, while the
/// canvas holds its presses for a place whose picture never comes
/// ([MovesWaitForTheirPictures.afterWhatCameFirst],
/// [PressesElsewhereGoAfter]). The app's own doors are
/// `what_came_first_goes_first_test`'s.
void main() {
  /// What happened, in the order it did.
  late List<String> done;
  late int at;
  late Set<int> there;
  late Completer<void> picture;
  late MovesWaitForTheirPictures moves;

  setUp(() {
    done = [];
    at = 0;
    there = {0};
    picture = Completer<void>();
    moves = MovesWaitForTheirPictures(
      stood: () => (scope: 'cut', at: at),
      isThere: (place) => there.contains(place.at),
      make: (place, {required givenUp}) => picture.future,
    );
    addTearDown(moves.dispose);
  });

  void goTo(int place) => moves.moveToPlace((scope: 'cut', at: place), () {
    at = place;
    done.add('at $place');
  });

  void step(int place, {bool repeated = false}) =>
      moves.inTurn(() => goTo(place), repeated: repeated);

  /// Everything a box takes, by [name] — a press's points with the place
  /// stood on as it took them.
  Widget box(String name) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (event) =>
        done.add('$name down ${event.localPosition.dx} on $at'),
    onPointerMove: (_) => done.add('$name move'),
    onPointerUp: (_) => done.add('$name up'),
    // A press taken back before it was ever handed on is no box's to hear.
    onPointerCancel: (_) => done.add('$name cancel'),
    onPointerSignal: (event) => done.add(
      '$name wheel ${event.localPosition.dx} '
      '${(event as PointerScrollEvent).scrollDelta.dy}',
    ),
    child: const SizedBox(width: 100, height: 100),
  );

  /// The canvas at the left, a panel at x 100, both under the one gate —
  /// itself off the window's corner.
  Future<void> aPage(WidgetTester tester) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.only(left: 10),
        child: PressesElsewhereGoAfter(
          moves: moves,
          child: Row(
            children: [
              PressesWaitForTheFrame(
                standing: (moves: moves, stands: true, isLaidOut: () => true),
                isLaidOut: () => true,
                child: box('canvas'),
              ),
              box('panel'),
            ],
          ),
        ),
      ),
    ),
  );

  const onTheCanvas = Offset(30, 300);
  const onThePanel = Offset(150, 300);

  /// [aPage] with a move to place 1 waiting and a press held for it.
  Future<void> aPressHeld(WidgetTester tester) async {
    // On the test's own clock, which its landing is heard on.
    picture = Completer<void>();
    await aPage(tester);
    goTo(1);
    await tester.pump();
    await tester.tapAt(onTheCanvas);
    await tester.pump();
    expect(done, isEmpty, reason: 'premise: held, the picture never coming');
    expect(moves.holdsPresses, isTrue, reason: 'premise');
  }

  const theStroke = ['at 1', 'canvas down 20.0 on 1', 'canvas up'];

  testWidgets('a press elsewhere goes after the one held, every point of it, '
      'and the move waits for no picture', (tester) async {
    await aPressHeld(tester);

    final press = await tester.startGesture(onThePanel);
    await press.moveTo(onThePanel + const Offset(5, 0));
    await tester.pump();
    await tester.pump();

    expect(done, [...theStroke, 'panel down 40.0 on 1', 'panel move']);
    await press.moveTo(onThePanel + const Offset(9, 0));
    await press.up();
    expect(done.skip(5), ['panel move', 'panel up'], reason: 'and on from it');
    expect(moves.holdsPresses, isFalse);
  });

  testWidgets('a press elsewhere goes at once where the canvas holds none', (
    tester,
  ) async {
    await aPage(tester);
    goTo(1);
    await tester.pump();

    await tester.tapAt(onThePanel);

    expect(done, ['panel down 40.0 on 0', 'panel up']);
    expect(moves.waitsFor.value, 1, reason: 'and the move waits on');
  });

  testWidgets('a wheel elsewhere goes through while a press is held', (
    tester,
  ) async {
    await aPressHeld(tester);

    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: onThePanel,
        scrollDelta: Offset(0, 7),
      ),
    );

    expect(done, ['panel wheel 40.0 7.0']);
    expect(moves.holdsPresses, isTrue, reason: 'which hurries nothing');
  });

  testWidgets('a press on the canvas between the landing and the frame it is '
      'built in goes to it all the same', (tester) async {
    await aPage(tester);
    goTo(1);
    await tester.pump();
    there.add(1);
    goTo(1);
    expect(done, ['at 1'], reason: 'premise: landed, its frame not built');

    await tester.tapAt(onTheCanvas);
    await tester.pump();

    expect(done, theStroke);
  });

  testWidgets('a step asked after a press goes after it, and one asked under '
      'it does not go', (tester) async {
    await aPressHeld(tester);
    step(2);
    // Stood on with its picture, and the step's place without: the step
    // waits for none either.
    there.add(1);
    moves.afterWhatCameFirst(() => done.add('saved'));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(done, [...theStroke, 'at 2', 'saved']);

    done.clear();
    there.add(2);
    goTo(3);
    await tester.pump();
    final pen = await tester.startGesture(onTheCanvas);
    expect(moves.holdsPresses, isTrue, reason: 'premise');
    step(4);
    moves.afterWhatCameFirst(() => done.add('saved'));
    await tester.pump();
    await tester.pump();
    await pen.up();
    expect(done, ['at 3', 'canvas down 20.0 on 3', 'saved', 'canvas up']);
  });

  testWidgets('a step asked as the move has landed, its press not handed on '
      'yet, goes after it', (tester) async {
    await aPressHeld(tester);
    there.addAll([1, 2]);
    picture.complete();
    await tester.idle();
    expect(done, ['at 1'], reason: 'premise: landed, its frame not built');

    step(2);
    await tester.pump();
    await tester.pump();

    expect(done, [...theStroke, 'at 2']);
  });

  testWidgets('what waits for no picture stays in line through a press and a '
      'move that take the steps out of it', (tester) async {
    await aPage(tester);
    goTo(1);
    step(2);
    moves.afterWhatCameFirst(() => done.add('saved'));
    await tester.tapAt(onTheCanvas);
    goTo(5);
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(done, contains('saved'));
    expect(done, isNot(contains('at 2')));
  });

  testWidgets('with nothing before it, it is done now — and a move that '
      'waits goes on waiting', (tester) async {
    await aPage(tester);
    moves.afterWhatCameFirst(() => done.add('first'));
    expect(done, ['first']);

    goTo(1);
    moves.afterWhatCameFirst(() => done.add('second'));
    expect(done, ['first', 'second']);
    expect(moves.waitsFor.value, 1);
  });

  testWidgets('a window out of sight is asked for the frame it takes', (
    tester,
  ) async {
    await aPressHeld(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    expect(SchedulerBinding.instance.framesEnabled, isFalse, reason: 'premise');

    moves.afterWhatCameFirst(() => done.add('closed'));

    expect(SchedulerBinding.instance.hasScheduledFrame, isTrue);
    await tester.pump();
    await tester.pump();
    expect(done, [...theStroke, 'closed']);
  });
}
