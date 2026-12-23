import 'package:flutter/rendering.dart';

/// A layer that shows an ANSWER nothing tells it the change of — where a
/// scroll stands, whether the frame up shows a row, which frame of a screen
/// is up — and so asks for it as every frame's scene is built.
///
/// 🚨ASKED IN EVERY FRAME, ADDED AGAIN ONLY IN THE ONE ITS ANSWER CHANGED IN
/// (card a-stroke-trails-three-times-tvpaints, 유저 2026-12-22: 「부하중이던
/// 조용하던 tvp나 클튜보다 지연 적어야해」). The scene is built in two walks:
/// what must be added again, asked of every layer
/// ([updateSubtreeNeedsAddToScene]), then the adding. The question belongs in
/// the first. ↩️It was asked as the layer was added, so the layer had to be
/// added to every scene ([Layer.alwaysNeedsAddToScene]) — and with it, all
/// around it that holds it, up to the window: a layer of each row of the
/// timeline had the docks handed to the engine again in every frame of a
/// stroke that changed nothing in them. 🔬The main PC under twelve suites of
/// tests, a stroke on an empty canvas (12-22): 45% of what the UI thread did
/// was handing over the scene, three quarters of that the two docks'.
mixin AskedAsTheSceneIsBuilt on Layer {
  /// Asks, keeping the answer to be added by — and says whether it is
  /// another than the one the layer was last asked for.
  bool asksAnew();

  @override
  void updateSubtreeNeedsAddToScene() {
    if (asksAnew()) {
      markNeedsAddToScene();
    }
    super.updateSubtreeNeedsAddToScene();
  }
}
