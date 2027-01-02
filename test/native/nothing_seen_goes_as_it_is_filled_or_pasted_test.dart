import 'package:flutter/widgets.dart' show Offset;

import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';

import '../helpers/cel_text_tool_harness.dart' show typeText;
import '../helpers/nothing_seen_goes.dart';

/// What fills, shapes, cuts, pastes and letters land
/// ([nothingSeenGoesAndComesBack]).
void main() => nothingSeenGoesAndComesBack({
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
});
