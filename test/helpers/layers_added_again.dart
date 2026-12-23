import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// The layers the next scene would add again were nothing to change before
/// it: asked of every layer as the scene asks
/// (`Layer.updateSubtreeNeedsAddToScene`), the frame before it done. What is
/// not here goes into the next scene as it is.
List<Layer> layersAddedAgain(WidgetTester tester) {
  for (final view in tester.binding.renderViews) {
    view.debugLayer!.updateSubtreeNeedsAddToScene();
  }
  return [
    for (final layer in tester.layers)
      if (layer.debugSubtreeNeedsAddToScene!) layer,
  ];
}
