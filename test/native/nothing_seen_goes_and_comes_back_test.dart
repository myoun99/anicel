import 'dart:async' show unawaited;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_correction.dart';
import 'package:anicel/src/models/brush_in_and_out.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart';
import 'package:anicel/src/services/command.dart' show PressedStep;
import 'package:anicel/src/ui/brush/brush_tool_state.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/an_app_on_the_glass.dart';
import '../helpers/cel_text_tool_harness.dart' show typeText;
import '../helpers/panel_finders.dart' show visibleCanvasPoint;
import '../helpers/settle_async.dart';
import '../helpers/wait_window.dart' show windowBehind;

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
/// 않는다」).
void main() {
  opensTheEnginesScreens();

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

  final acts = <String, Future<void> Function(AppOnTheGlass app)>{
    'a pen lifted': lifted,
    'lines one after another, no frame between': (app) async {
      for (var line = 1; line < 5; line += 1) {
        final pen = await app.aLine(
          Offset(-200, line * 30),
          eachSeen: line == 1,
        );
        await pen.up();
        await app.tester.idle();
      }
    },
    'a steadied line with an in and an out': (app) async {
      app.tool = app.tool.copyWith(
        size: 12,
        correction: const BrushCorrection(stabilization: 80, postStrength: 60),
        inAndOut: const BrushInAndOut(inLength: 40, outLength: 60),
      );
      await lifted(app);
    },
    'an eraser over a line': (app) async {
      await takeUp(app, CanvasTool.eraser);
      await lifted(app, from: drawn);
    },
    'a brush that mixes what it goes over': (app) async {
      app.tool = app.tool.copyWith(mixesGroundColor: true, size: 20);
      await lifted(app, from: drawn);
    },
    'a line let go of': (app) async {
      final pen = await app.aLine(beside);
      await pen.cancel();
    },
    'a bucket': (app) async {
      final steps = app.session.historyManager.undoCount;
      await takeUp(app, CanvasTool.fill);
      await tap(app, const Offset(-200, 80));
      await landed(app, steps);
    },
    'a shape filled': (app) async {
      final steps = app.session.historyManager.undoCount;
      app.tool = app.tool.copyWith(fillShape: CanvasShapeKind.rect);
      await takeUp(app, CanvasTool.fillShape);
      await drag(app, beside, const Offset(90, 60));
      await landed(app, steps);
    },
    'a shape drawn': (app) async {
      final steps = app.session.historyManager.undoCount;
      await takeUp(app, CanvasTool.shape);
      await drag(app, beside, const Offset(90, 60));
      await landed(app, steps);
    },
    'a transform confirmed': (app) async {
      await aTransform(app);
      await confirm(app);
    },
    'a transform let go of': (app) async {
      await aTransform(app);
      await app.tester.sendKeyEvent(LogicalKeyboardKey.escape);
    },
    'a transform landed by another tool': (app) async {
      await aTransform(app);
      await windowBehind(app.tester, () => takeUp(app, CanvasTool.brush));
    },
    'a transform landed by an undo': (app) async {
      await aTransform(app);
      app.session.undo();
    },
    'what a marquee holds, moved': (app) async {
      await aMarquee(app);
      await takeUp(app, CanvasTool.move);
      await drag(app, const Offset(-130, 18), const Offset(30, 60));
      await app.frames(4);
      await confirm(app);
    },
    'pixels cut': (app) async {
      await aMarquee(app);
      await clipboard(app, PixelClipboardVerb.cut);
    },
    'pixels pasted': (app) async {
      await aMarquee(app);
      await clipboard(app, PixelClipboardVerb.cut);
      await app.frames(4);
      app.seen.clear();
      await clipboard(app, PixelClipboardVerb.pasteAbove);
    },
    'a piece cut out and stamped': (app) async {
      final steps = app.session.historyManager.undoCount;
      await takeUp(app, CanvasTool.cut);
      await drag(app, const Offset(-220, -20), const Offset(140, 70));
      await app.frames(4);
      await takeUp(app, CanvasTool.cutStamp);
      await tap(app, const Offset(-150, 70));
      await landed(app, steps);
    },
    'the pixels of a colour made another': (app) => pressed(
      app,
      app.session.pixelVerbs.pixelVerbStep(CelPixelVerb.replaceColour),
    ),
    'a text set': (app) async {
      await takeUp(app, CanvasTool.text);
      await tap(app, const Offset(-150, 60));
      await app.frames(2);
      await typeText(app.tester, 'A');
      await app.inRealTime(4);
      await takeUp(app, CanvasTool.brush);
    },
    'an undo': (app) async => app.session.undo(),
    'a redo': (app) async {
      app.session.undo();
      await app.frames(4);
      app.seen.clear();
      app.session.redo();
    },
    'a line undone as the pen lifts': (app) async {
      await lifted(app);
      app.session.undo();
    },
    'another frame as the pen lifts': (app) async {
      await lifted(app);
      app.session.selectFrameIndex(1);
    },
    'another row as the pen lifts': (app) async {
      await lifted(app);
      app.session.layerStack.addLayer();
    },
    'another tool as the pen lifts': (app) async {
      await lifted(app);
      app.tool = app.tool.copyWith(tool: CanvasTool.move);
    },
  };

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

        if (_goesAndComesBack(app.seen)) {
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

/// Whether one of [inks] is less than one before it and one after.
bool _goesAndComesBack(List<int> inks) {
  var most = 0;
  var least = 0;
  for (final ink in inks) {
    if (ink > least && least < most) {
      return true;
    }
    if (ink >= most) {
      most = least = ink;
    } else {
      least = ink;
    }
  }
  return false;
}
