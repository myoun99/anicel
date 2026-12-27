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

  /// The boxes that are laid out for where they stand, by name.
  late Map<String, bool> laidOut;

  /// What a press on a box does there, by the box's name — of itself, as a
  /// canvas that goes to the row pressed.
  late Map<String, void Function()> does;

  setUp(() {
    done = [];
    laidOut = {'canvas': true, 'sheet': true};
    does = {};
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

  void key(String what) => moves.inTurn(
    () => done.add('$what on $at'),
    repeated: false,
    stays: true,
  );

  /// Everything a box takes, by [name] — a press's points with the place
  /// stood on as it took them.
  Widget box(String name) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (event) {
      done.add('$name down ${event.localPosition.dx} on $at');
      does[name]?.call();
    },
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

  /// The canvas at the left, a panel at x 100 and a sheet's canvas at x 200,
  /// all under the one gate — itself off the window's corner. The sheet's
  /// alone, where it is [inTheEditor] no more. [canvas] is the box the
  /// canvas is: another is another canvas in its place. It [stands] but
  /// under a run.
  Future<void> aPage(
    WidgetTester tester, {
    bool inTheEditor = true,
    String canvas = 'canvas',
    bool stands = true,
  }) {
    // On the test's own clock, which its landing is heard on.
    picture = Completer<void>();
    final sheet = PressesWaitForTheFrame(
      standing: null,
      isLaidOut: () => laidOut['sheet']!,
      child: box('sheet'),
    );
    return tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Padding(
          padding: const EdgeInsets.only(left: 10),
          child: !inTheEditor
              ? Row(children: [sheet])
              : PressesElsewhereGoAfter(
                  moves: moves,
                  child: Row(
                    children: [
                      PressesWaitForTheFrame(
                        key: ValueKey(canvas),
                        standing: (
                          moves: moves,
                          stands: stands,
                          isLaidOut: () => laidOut[canvas]!,
                        ),
                        isLaidOut: () => true,
                        child: box(canvas),
                      ),
                      box('panel'),
                      sheet,
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  const onTheCanvas = Offset(30, 300);
  const onThePanel = Offset(150, 300);
  const onTheSheet = Offset(250, 300);

  /// [aPage] with a move to place 1 waiting and a press held for it.
  Future<void> aPressHeld(WidgetTester tester) async {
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

  testWidgets('🚨the strokes go as soon as the move has landed and its frame '
      'is built, all in one, where nothing else is in line', (tester) async {
    await aPressHeld(tester);
    await tester.tapAt(onTheCanvas + const Offset(7, 0));
    there.add(1);
    picture.complete();
    await tester.idle();
    expect(done, ['at 1'], reason: 'premise: landed, its frame not built');

    await tester.pump();

    expect(done, [...theStroke, 'canvas down 27.0 on 1', 'canvas up']);
  });

  // Card an-undo-pressed-between-two-quick-strokes-is-lost-while-a-frame-
  // comes (2026-12-27).
  testWidgets('🚨what is asked between two strokes is done between them', (
    tester,
  ) async {
    await aPressHeld(tester);
    moves.afterWhatCameFirst(() => done.add('saved'));
    await tester.tapAt(onTheCanvas);
    await tester.tapAt(onThePanel);
    await tester.tapAt(onTheCanvas);
    for (var i = 0; i < 6; i += 1) {
      await tester.pump();
    }

    const stroke = ['canvas down 20.0 on 1', 'canvas up'];
    expect(done, [
      ...theStroke,
      'saved',
      ...stroke,
      'panel down 40.0 on 1',
      'panel up',
      ...stroke,
    ]);
  });

  testWidgets('🚨a key pressed between two strokes acts between them, once '
      'the picture is there', (tester) async {
    await aPressHeld(tester);
    key('undo');
    await tester.tapAt(onTheCanvas);
    await tester.pump();
    await tester.pump();
    expect(done, isEmpty, reason: 'no key hurries a picture');

    there.add(1);
    picture.complete();
    await tester.idle();
    for (var i = 0; i < 3; i += 1) {
      await tester.pump();
    }
    expect(done, [
      ...theStroke,
      'undo on 1',
      'canvas down 20.0 on 1',
      'canvas up',
    ]);
  });

  testWidgets('🚨a step a key was pressed after stays with it: the key acts '
      'where it was asked to', (tester) async {
    await aPage(tester);
    goTo(1);
    step(2);
    key('delete');
    step(3);
    await tester.tapAt(onTheCanvas);
    there.addAll([1, 2, 3]);
    picture.complete();
    await tester.idle();
    for (var i = 0; i < 4; i += 1) {
      await tester.pump();
    }

    expect(done, [
      'at 1',
      'at 2',
      'delete on 2',
      'canvas down 20.0 on 2',
      'canvas up',
    ], reason: 'and the step after it goes with the pen');
  });

  testWidgets('a press elsewhere goes after a key in line, with no stroke '
      'held', (tester) async {
    await aPage(tester);
    goTo(1);
    key('undo');
    await tester.tapAt(onThePanel);
    expect(done, ['at 1'], reason: 'which waits for no picture then');
    await tester.pump();
    await tester.pump();

    expect(done, ['at 1', 'undo on 1', 'panel down 40.0 on 1', 'panel up']);
  });

  testWidgets('a key stays through a move to a place — a scrub under way — '
      'and goes with the places', (tester) async {
    await aPage(tester);
    goTo(1);
    key('undo');
    goTo(2);
    there.add(2);
    picture.complete();
    await tester.idle();
    await tester.pump();
    expect(done, ['at 2', 'undo on 2']);

    done.clear();
    picture = Completer<void>();
    goTo(4);
    key('undo');
    goTo(0);
    await tester.pump();
    expect(done, ['at 0', 'undo on 0'], reason: 'one there at once, too');

    done.clear();
    goTo(4);
    key('undo');
    moves.letGo();
    goTo(5);
    key('redo');
    goTo(0);
    await tester.pump();
    await tester.pump();
    expect(done, ['at 0', 'redo on 0']);
  });

  testWidgets('a stroke held is drawn though the move it waited for is let go '
      'of', (tester) async {
    await aPressHeld(tester);

    moves.letGo();
    await tester.pump();

    expect(done, ['canvas down 20.0 on 0', 'canvas up']);
  });

  testWidgets('…or the canvas stands no more, a run begun', (tester) async {
    await aPressHeld(tester);

    await aPage(tester, stands: false);
    await tester.pump();

    expect(done, theStroke);
  });

  testWidgets('a canvas that stands again after a run is waited for as before '
      'it', (tester) async {
    await aPage(tester, stands: false);
    await aPage(tester);
    goTo(1);
    await tester.tapAt(onTheCanvas);
    await tester.pump();

    expect(done, isEmpty);
    expect(moves.holdsPresses, isTrue);
  });

  testWidgets('a press the canvas takes as it comes lets the steps in line go '
      'too', (tester) async {
    await aPage(tester);
    goTo(1);
    step(2);
    there.addAll([1, 2]);
    picture.complete();
    await tester.idle();
    expect(done, ['at 1'], reason: 'premise: landed, the step still in line');

    await tester.tapAt(onTheCanvas);
    await tester.pump();
    await tester.pump();

    expect(done, theStroke);
  });

  testWidgets('what fails in its turn stops nothing behind it', (tester) async {
    await aPressHeld(tester);
    moves.afterWhatCameFirst(() => throw StateError('no room to save'));
    await tester.tapAt(onThePanel);
    for (var i = 0; i < 4; i += 1) {
      await tester.pump();
    }

    expect(tester.takeException(), isStateError);
    expect(done, [...theStroke, 'panel down 40.0 on 1', 'panel up']);
  });

  testWidgets('a key asked under a pen held down acts as the pen draws on, '
      'and a step does not', (tester) async {
    await aPage(tester);
    goTo(1);
    await tester.pump();
    final pen = await tester.startGesture(onTheCanvas);
    step(2);
    key('undo');
    there.addAll([1, 2]);
    picture.complete();
    await tester.idle();
    await tester.pump();
    await tester.pump();
    await pen.up();

    expect(done, ['at 1', 'canvas down 20.0 on 1', 'undo on 1', 'canvas up']);
  });

  testWidgets('🚨a stroke behind one that moves the canvas goes where that '
      'one leaves it, laid out', (tester) async {
    await aPressHeld(tester);
    await tester.tapAt(onTheCanvas);
    await tester.tapAt(onTheCanvas);
    // The first goes to a place whose picture is not there, the second
    // leaves the canvas to be laid out again.
    does['canvas'] = () {
      does['canvas'] = () {
        does.clear();
        laidOut['canvas'] = false;
      };
      picture = Completer<void>();
      goTo(2);
    };
    there.add(1);
    picture.complete();
    await tester.idle();
    await tester.pump();
    await tester.pump();
    expect(done, theStroke, reason: 'the second waits for place 2');

    picture.complete();
    await tester.idle();
    await tester.pump();
    const second = ['at 2', 'canvas down 20.0 on 2', 'canvas up'];
    expect(done, [...theStroke, ...second], reason: 'the third, for a frame');
    laidOut['canvas'] = true;
    await tester.pump();
    expect(done.skip(theStroke.length + second.length), [
      'canvas down 20.0 on 2',
      'canvas up',
    ]);
  });

  testWidgets('what a press asks as it goes is done in its turn, before what '
      'came after it', (tester) async {
    await aPressHeld(tester);
    does['panel'] = () {
      moves.afterWhatCameFirst(() => done.add('saved by the panel'));
      // As a button does what must hear its own lift first.
      scheduleMicrotask(() => step(2));
    };
    await tester.tapAt(onThePanel);
    there.addAll([1, 2]);
    await tester.tapAt(onTheCanvas);
    for (var i = 0; i < 4; i += 1) {
      await tester.pump();
    }

    expect(done, [
      ...theStroke,
      'panel down 40.0 on 1',
      'saved by the panel',
      'panel up',
      'at 2',
      'canvas down 20.0 on 2',
      'canvas up',
    ]);
  });

  testWidgets('a stroke is drawn though the place it waited for is left', (
    tester,
  ) async {
    var scope = 'cut';
    final other = MovesWaitForTheirPictures(
      stood: () => (scope: scope, at: at),
      isThere: (place) => there.contains(place.at),
      make: (place, {required givenUp}) => picture.future,
    );
    addTearDown(other.dispose);
    moves = other;
    await aPressHeld(tester);
    scope = 'another cut';
    picture.complete();
    await tester.idle();
    await tester.pump();

    expect(done, ['canvas down 20.0 on 0', 'canvas up']);
  });

  testWidgets('the strokes held go to the canvas that is there by their '
      'turn, and nothing is asked of the one gone', (tester) async {
    await aPressHeld(tester);
    await tester.tapAt(onTheCanvas);
    laidOut['another'] = true;
    await aPage(tester, canvas: 'another');
    laidOut.remove('canvas');
    moves.letGo();
    await tester.pump();
    await tester.pump();

    const stroke = ['another down 20.0 on 0', 'another up'];
    expect(done, [...stroke, ...stroke]);
  });

  testWidgets('a sheet\'s stroke waits for its tool, and for no picture of '
      'the playhead\'s', (tester) async {
    await aPage(tester);
    goTo(1);
    laidOut['sheet'] = false;
    await tester.tapAt(onTheSheet);
    laidOut['sheet'] = true;
    await tester.pump();

    expect(done, ['at 1', 'sheet down 40.0 on 1', 'sheet up']);
  });

  testWidgets('a sheet\'s stroke has its turn in the same line', (
    tester,
  ) async {
    await aPage(tester);
    laidOut['sheet'] = false;
    await tester.tapAt(onTheSheet);
    moves.afterWhatCameFirst(() => done.add('saved'));
    expect(done, isEmpty, reason: 'the sheet is not laid out for its tool');
    laidOut['sheet'] = true;
    await tester.pump();
    await tester.pump();

    expect(done, ['sheet down 40.0 on 0', 'sheet up', 'saved']);
  });

  testWidgets('…and a line of its own outside the editor', (tester) async {
    await aPage(tester, inTheEditor: false);
    laidOut['sheet'] = false;
    await tester.tapAt(onTheCanvas);
    expect(done, isEmpty);
    await tester.pump();

    expect(done, ['sheet down 20.0 on 0', 'sheet up']);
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

  testWidgets('…the frame a stroke before it asked for in vain, too', (
    tester,
  ) async {
    await aPage(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    laidOut['canvas'] = false;
    await tester.tapAt(onTheCanvas);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
    expect(done, isEmpty, reason: 'premise: held, with no frame to come');

    moves.afterWhatCameFirst(() => done.add('closed'));

    expect(SchedulerBinding.instance.hasScheduledFrame, isTrue);
    await tester.pump();
    await tester.pump();
    expect(done, ['canvas down 20.0 on 0', 'canvas up', 'closed']);
  });
}
