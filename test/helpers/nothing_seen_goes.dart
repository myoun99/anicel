import 'dart:async' show unawaited;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/services/command.dart' show PressedStep;
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/ants_in_the_picture.dart';

import 'a_canvas_standing_on_a_frame.dart';
import 'an_app_on_the_glass.dart';
import 'panel_finders.dart' show visibleCanvasPoint;
import 'settle_async.dart';
import 'wait_window.dart' show windowBehind;

/// 🚨★★★WHAT IS SEEN OF THE CANVAS NEVER GOES AND COMES BACK: whatever
/// lands, whatever is let go of, whatever is taken up right after — no
/// picture on the way shows less than the one before it AND the one after.
/// With the canvas seen beneath the window, and in the app's own frames.
///
/// 🗣️유저 2026-12-23 (card a-line-goes-for-one-picture-as-the-pen-lifts-
/// beneath-the-window): 「펜업시 간헐적으로 1프레임 선이 사라졌다가 다시
/// 생겨」 · 「빠진그림건은 변형확정 순간에도 생기는데 그거도 없어지는 해결맞지?
/// 근본적인 해결이라면」. What lands lets go of what was in the hand in the
/// call that commits it, and the cel as committed comes with the next build:
/// what is drawn between the two holds neither.
///
/// Counted as ink, not as what it is of: what nobody has thought of yet is
/// caught by the same line (관제 the same day, 「나간 그림의 잉크가 줄지
/// 않는다」). The ants are no ink, and are in no picture here: an outline in
/// the hand goes as the hand lets go of it, over the picture or in it.
///
/// Each file that calls this has acts of its own, and a file runs in a
/// process of its own. ↩️All twenty-five were one file's: on a full machine
/// its case beneath the window took 554 s of the 600 a test is given
/// (2027-01-02).
void nothingSeenGoesAndComesBack(
  Map<String, Future<void> Function(AppOnTheGlass app)> acts,
) {
  opensTheEnginesScreens();
  setUp(() => AntsInThePicture.debugNone = true);
  tearDown(() => AntsInThePicture.debugNone = false);

  for (final beneath in const [true, false]) {
    final how = beneath ? 'beneath the window' : 'in the app\'s own frames';
    testWidgets(how, (tester) async {
      final app = await AppOnTheGlass.open(tester, beneath: beneath);
      final hand = app.tool;
      final bare = app.session.historyManager.undoCount;
      final wentAndCameBack = <String, List<int>>{};
      for (final MapEntry(key: said, value: act) in acts.entries) {
        app.tool = hand;
        await lifted(app, from: drawn);
        await app.frames(4);
        final line = app.session.historyManager.undoCount;
        expect(line, bare + 1, reason: '⛔premise: a line, before $said');
        expect(
          app.seesThrough,
          beneath,
          reason: '⛔premise: seen $how, before $said',
        );
        expect(app.seen.last, greaterThan(100), reason: '⛔premise: a line');

        app.seen.clear();
        await act(app);
        await tester.idle();
        await app.frames(4);

        if (goesAndComesBack(app.seen)) {
          wentAndCameBack[said] = [...app.seen];
        }
        // As it was before. An undo may walk first to where its edit was
        // made, and the walk waits for that frame's picture.
        app.selection.setRegion(null);
        app.tool = hand;
        await app.frames(1);
        final undone = await settleAsync(tester, () {
          final more = app.session.historyManager.undoCount > bare;
          if (more) {
            app.session.undo();
          }
          return !more;
        }, step: const Duration(milliseconds: 16));
        expect(undone, isTrue, reason: '⛔premise: a bare canvas after $said');
        app.session.selectFrameIndex(0);
        await app.inRealTime(2);
      }
      expect(wentAndCameBack, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  }
}

/// The line every act starts from, this far from the canvas's middle.
const drawn = Offset(-200, 0);
const beside = Offset(-200, 40);

Future<void> lifted(AppOnTheGlass app, {Offset from = beside}) async {
  final pen = await app.aLine(from);
  await pen.up();
}

Future<void> takeUp(AppOnTheGlass app, CanvasTool tool) async {
  app.tool = app.tool.copyWith(tool: tool);
  await app.frames(2);
}

Future<void> drag(AppOnTheGlass app, Offset from, Offset by) async {
  final hand = await app.aLine(from, step: by / 4);
  await hand.up();
}

Future<void> tap(AppOnTheGlass app, Offset at) => app.tester.tapAt(
  visibleCanvasPoint(app.tester, offset: at),
  kind: PointerDeviceKind.stylus,
);

/// Till one more step than [steps] can be undone, in real time.
Future<void> landed(AppOnTheGlass app, int steps) async => expect(
  await settleAsync(
    app.tester,
    () => app.session.historyManager.undoCount > steps,
    step: const Duration(milliseconds: 16),
  ),
  isTrue,
  reason: '⛔premise: it landed',
);

/// A box round what is drawn, moved.
Future<void> aTransform(AppOnTheGlass app) async {
  await takeUp(app, CanvasTool.move);
  app.selection.beginTransform();
  await app.frames(4);
  await drag(app, const Offset(-178, 13), const Offset(30, 60));
  await app.frames(4);
  expect(app.selection.movePending, isTrue, reason: '⛔premise');
}

Future<void> confirm(AppOnTheGlass app) => windowBehind(
  app.tester,
  () => app.tester.sendKeyEvent(LogicalKeyboardKey.enter),
);

/// A marquee over a part of the line.
Future<void> aMarquee(AppOnTheGlass app) async {
  await takeUp(app, CanvasTool.select);
  await drag(app, const Offset(-152, -30), const Offset(80, 90));
  await app.frames(2);
  expect(app.selection.region, isNotNull, reason: '⛔premise');
}

Future<void> pressed(AppOnTheGlass app, PressedStep press) async {
  var ready = press.ahead == null;
  unawaited(press.ahead?.call((_) {}).then((_) => ready = true));
  await settleAsync(app.tester, () => ready);
  press.step();
}

Future<void> clipboard(AppOnTheGlass app, PixelClipboardVerb verb) =>
    pressed(app, app.session.pixelVerbs.pixelClipboardVerbStep(verb));
