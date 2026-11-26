import 'package:flutter/foundation.dart' show protected;
import 'package:flutter/rendering.dart';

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
/// (2026-11-26).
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
