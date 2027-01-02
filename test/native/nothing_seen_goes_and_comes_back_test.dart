import 'package:flutter/widgets.dart' show Offset;

import 'package:anicel/src/models/brush_correction.dart';
import 'package:anicel/src/models/brush_in_and_out.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';

import '../helpers/nothing_seen_goes.dart';

/// The lines a pen draws, and what is done right after one
/// ([nothingSeenGoesAndComesBack]).
void main() => nothingSeenGoesAndComesBack({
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
});
