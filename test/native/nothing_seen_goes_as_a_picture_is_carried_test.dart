import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show Offset;

import 'package:anicel/src/ui/brush/brush_tool_state.dart';

import '../helpers/nothing_seen_goes.dart';
import '../helpers/wait_window.dart' show windowBehind;

/// What is carried over the canvas: a transform, and what a marquee holds
/// ([nothingSeenGoesAndComesBack]).
void main() => nothingSeenGoesAndComesBack({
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
});
