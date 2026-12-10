import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/screens_turn.dart';
import 'package:anicel/src/services/wait_window.dart'
    show StepUnderWay, WaitWindow;
import 'package:anicel/src/ui/dialogs/app_progress_dialog.dart';
import 'package:anicel/src/ui/dialogs/behind_the_wait_window.dart';

/// 🗣️F-566 (유저 2026-11-05): 「변형도 셀 하나만 할때는 진행창안띄움. 다른
/// 블록에 걸쳐서 변형할때만 진행창뜸. 그러니 우리도 색변환이던 뭐던 …
/// 대상이 여러블록일때만 띄우도록. 대상이 한 블록이면 안띄움」.
///
/// The doors' one entrance: a step on one block is taken at the press, with
/// no window on any frame; a step on two stands behind it. Work ahead off
/// the UI thread stands behind it whatever it reaches — a wait.
///
/// 🗣️a-single-cel-confirm-still-waits-for-the-gpu-in-its-step-Q1 (유저
/// 2026-12-09: 「상자는 착지가 다 될 때까지 그대로, 그다음 한 번에 닫힘」): a
/// step on one block that works something out ahead is taken once that is
/// worked out, with no window — and at once, where it stands, as anything
/// comes first: a key, another step, a window ([StepUnderWay]).
void main() {
  /// What a shortcut of Z found taken when it ran.
  var stepsAtTheShortcut = -1;
  var steps = 0;

  Future<BuildContext> pump(WidgetTester tester) async {
    late BuildContext pressedIn;
    steps = 0;
    stepsAtTheShortcut = -1;
    addTearDown(StepUnderWay.instance.settle);
    await tester.pumpWidget(
      MaterialApp(
        home: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyZ): () =>
                stepsAtTheShortcut = steps,
          },
          child: Focus(
            autofocus: true,
            child: Builder(
              builder: (context) {
                pressedIn = context;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    return pressedIn;
  }

  /// A step on one block whose work ahead is done once [worked] is.
  Future<void> underWay(
    BuildContext context,
    Completer<void> worked, {
    void Function()? step,
  }) => takeBehindTheWaitWindow(
    context,
    (ahead: (_) => worked.future, step: step ?? () => steps += 1),
    window: AppWaitWindow.working('work'),
    blocks: const ['A1'],
  );

  /// How many of the next frames the wait window was up in.
  Future<int> framesUp(WidgetTester tester) async {
    var up = 0;
    for (var frame = 0; frame < 6; frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
      if (find.byType(AppProgressDialog).evaluate().isNotEmpty) {
        up += 1;
      }
    }
    return up;
  }

  testWidgets('one block, named on every frame of its hold: taken at the '
      'press, and no window is ever up', (tester) async {
    final context = await pump(tester);
    var steps = 0;
    final taken = takeBehindTheWaitWindow(
      context,
      (ahead: null, step: () => steps += 1),
      window: AppWaitWindow.working('work'),
      blocks: const ['A1', 'A1', 'A1'],
    );
    expect(steps, 1, reason: 'taken at the press, before any frame');
    expect(await framesUp(tester), 0);
    await taken;
  });

  testWidgets('one block with work ahead: no window on any frame, and the '
      'step taken once the work is done', (tester) async {
    final context = await pump(tester);
    final worked = Completer<void>();
    var done = false;
    unawaited(underWay(context, worked).then((_) => done = true));
    expect(steps, 0, reason: 'its work ahead first');
    expect(StepUnderWay.instance.isUnderWay, isTrue);
    expect(await framesUp(tester), 0);
    expect(steps, 0, reason: 'frames go on while it works');
    worked.complete();
    await tester.pump();
    expect((steps, done), (1, true));
    expect(StepUnderWay.instance.isUnderWay, isFalse);
  });

  testWidgets('a key as it works takes the step first, before any shortcut; '
      'a key let go does not', (tester) async {
    final context = await pump(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    unawaited(underWay(context, Completer<void>()));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(steps, 0, reason: 'a key let go is no key that comes');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    expect(stepsAtTheShortcut, 1, reason: 'the shortcut found it taken');
  });

  testWidgets('a step pressed as one works lands after it, and a window '
      'stands up over it landed', (tester) async {
    final context = await pump(tester);
    final order = <String>[];
    unawaited(
      underWay(context, Completer<void>(), step: () => order.add('first')),
    );
    unawaited(
      takeBehindTheWaitWindow(
        context,
        (ahead: null, step: () => order.add('second')),
        window: AppWaitWindow.working('work'),
        blocks: const ['A1'],
      ),
    );
    expect(order, ['first', 'second']);
    unawaited(
      underWay(context, Completer<void>(), step: () => order.add('third')),
    );
    final behind = AppWaitWindow.working(
      'save',
    ).standBehind<void>(context, (_) async => order.add('behind'));
    expect(order, ['first', 'second', 'third'], reason: 'before the window');
    await tester.pump();
    await tester.pump();
    await behind;
    expect(order.last, 'behind');
  });

  testWidgets('an undo pressed as one works is of what was pressed before '
      'it — a step taken with no window, its undo too', (tester) async {
    final context = await pump(tester);
    final order = <String>[];
    unawaited(
      underWay(context, Completer<void>(), step: () => order.add('first')),
    );
    await stepBehindTheWaitWindow(
      context,
      (window: _NoWindow(), ahead: null),
      () => order.add('undo'),
    );
    expect(order, ['first', 'undo']);
  });

  testWidgets('a second step taken as one works lands after it, the one '
      'under way at a time', (tester) async {
    await pump(tester);
    final order = <String>[];
    final never = Completer<void>();
    unawaited(
      StepUnderWay.instance.take(() => order.add('a'), (_) => never.future),
    );
    unawaited(
      StepUnderWay.instance.take(() => order.add('b'), (_) => never.future),
    );
    expect(order, ['a']);
    expect(StepUnderWay.instance.isUnderWay, isTrue);
    StepUnderWay.instance.settle();
    expect(order, ['a', 'b']);
  });

  testWidgets('one taken where it stands lets go of its work ahead: it takes '
      'no next stretch, and leaves no turn of the screen waiting', (
    tester,
  ) async {
    final context = await pump(tester);
    var stretches = 0;
    unawaited(
      takeBehindTheWaitWindow(
        context,
        (
          ahead: (_) async {
            stretches += 1;
            await theScreensTurn();
            stretches += 1;
          },
          step: () => steps += 1,
        ),
        window: AppWaitWindow.working('work'),
        blocks: const ['A1'],
      ),
    );
    expect(stretches, 1, reason: 'a stretch worked, its turn waited on');
    StepUnderWay.instance.settle();
    expect(steps, 1);
    // A turn of the screen is a timer of no length: its time comes here.
    await tester.pump(Duration.zero);
    expect(stretches, 1, reason: 'let go of at the turn it waited on');
  });

  testWidgets('a work ahead back from a wait of its own once its step was '
      'taken takes no turn of the screen either', (tester) async {
    final context = await pump(tester);
    final told = Completer<void>();
    var stretches = 0;
    unawaited(
      underWay(context, told).then((_) {}),
    );
    unawaited(
      takeBehindTheWaitWindow(
        context,
        (
          ahead: (_) async {
            await told.future;
            stretches += 1;
            await theScreensTurn();
            stretches += 1;
          },
          step: () => steps += 1,
        ),
        window: AppWaitWindow.working('work'),
        blocks: const ['A1'],
      ),
    );
    expect(steps, 1, reason: 'the first, taken as the second came');
    StepUnderWay.instance.settle();
    expect(steps, 2);
    told.complete();
    await tester.pump(Duration.zero);
    expect(stretches, 1, reason: 'back from its wait, a stretch');
    await tester.pump(Duration.zero);
    expect(stretches, 1, reason: 'and no turn after it');
  });

  testWidgets('one whose work ahead fails takes no step, and says so', (
    tester,
  ) async {
    final context = await pump(tester);
    final worked = Completer<void>();
    Object? said;
    unawaited(underWay(context, worked).catchError((Object e) => said = e));
    worked.completeError(StateError('the work failed'));
    await tester.pump();
    expect(steps, 0);
    expect(said, isA<StateError>());
    expect(StepUnderWay.instance.isUnderWay, isFalse);
  });

  testWidgets('two blocks: the step waits for the window\'s first frame, '
      'and the window is up', (tester) async {
    final context = await pump(tester);
    var steps = 0;
    final taken = takeBehindTheWaitWindow(
      context,
      (ahead: null, step: () => steps += 1),
      window: AppWaitWindow.working('work'),
      blocks: const ['A1', 'B1'],
    );
    expect(steps, 0, reason: 'the window is drawn first');
    expect(await framesUp(tester), greaterThan(0));
    expect(steps, 1);
    await taken;
  });

  testWidgets('work ahead stands behind the window, on one block too', (
    tester,
  ) async {
    final context = await pump(tester);
    var steps = 0;
    final taken = workAheadBehindTheWaitWindow(
      context,
      () => steps += 1,
      window: AppWaitWindow.working('work'),
      ahead: (_) async {},
    );
    expect(await framesUp(tester), greaterThan(0));
    expect(steps, 1);
    await taken;
  });
}

/// A window the app did not draw: nothing to stand behind.
final class _NoWindow implements WaitWindow {}
