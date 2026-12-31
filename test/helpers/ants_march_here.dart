import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/canvas/ants_march.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';

/// The march of the ants, for a selection layer a test mounts with no panel
/// to hand its own, over a canvas whose picture has none in it: the app
/// draws them all. Let go of with the test.
AntsMarch antsMarchHere() {
  final picture = PictureUpView();
  final march = AntsMarch(const TestVSync(), picture);
  addTearDown(() {
    march.dispose();
    picture.dispose();
  });
  return march;
}
