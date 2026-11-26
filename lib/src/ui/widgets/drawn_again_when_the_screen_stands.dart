import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../native/lost_screen.dart';

/// 🚨THE SCREEN STOOD AGAIN IN A CONTEXT MADE ANEW (board
/// the-screen-stands-again-but-the-apps-own-pictures-do-not, 검증
/// 2026-11-26 09:17): an image a render object made in the old context
/// draws empty in the new one — the panels stood as their bare plates till
/// something in them moved. A render object holding such an image hears
/// it while attached, lets go of the image and paints again
/// ([drawAgainOnTheNewScreen]).
///
/// ⛔ONE HEARING FOR EVERY SUCH RENDER OBJECT: the still and static
/// rasters each wrote it out, and the brush tip grid made a third
/// (2026-11-26). A widget's state holding one hears it in
/// [ShownAgainWhenTheScreenStands].
mixin DrawnAgainWhenTheScreenStands on RenderObject {
  /// Lets go of every image made in the context that went, and asks to be
  /// painted again.
  @protected
  void drawAgainOnTheNewScreen();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    LostScreen.stoodAgain.addListener(drawAgainOnTheNewScreen);
  }

  @override
  void detach() {
    LostScreen.stoodAgain.removeListener(drawAgainOnTheNewScreen);
    super.detach();
  }
}

/// [DrawnAgainWhenTheScreenStands] for a widget's state holding an image
/// made in the screen's context: it hears the stand while it lives.
///
/// ⛔ONE HEARING FOR EVERY SUCH STATE: a preset's stroke row and the live
/// stroke each wrote it out, and the cut piece's host made a third
/// (2026-11-26).
mixin ShownAgainWhenTheScreenStands<W extends StatefulWidget> on State<W> {
  /// Lets go of every image made in the context that went, and asks for
  /// what it shows again.
  @protected
  void drawAgainOnTheNewScreen();

  @override
  void initState() {
    super.initState();
    LostScreen.stoodAgain.addListener(drawAgainOnTheNewScreen);
  }

  @override
  void dispose() {
    LostScreen.stoodAgain.removeListener(drawAgainOnTheNewScreen);
    super.dispose();
  }
}
