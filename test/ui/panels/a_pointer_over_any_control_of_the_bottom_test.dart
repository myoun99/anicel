import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/conte/conte_tab_host.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/pointer_sweep.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// A lane turned down in the timeline, then each panel of the bottom
/// ([PointerSweep]).
void main() {
  PointerSweep.register();

  testWidgets('🎯a pointer going onto any control of a lane, the storyboard, '
      'the conte or the envelope leaves every region drawn from its image, '
      'and lights it where it stands', (tester) async {
    final pointer = await PointerSweep.ofTheApp(tester);
    pointer.leaveWhatStands();
    await pointer.press(
      find.namedWhere((name) => name.startsWith('timeline-lane-toggle-')),
    );
    await pointer.over('a lane');
    for (final panel in const ['storyboard', 'conte', 'envelope']) {
      await pointer.press(PointerSweep.keyed('timeline-mode-$panel-button'));
      await pointer.over('the $panel');
      // The sheets ask for their pictures: each lands before the next
      // panel, and before the test ends.
      if (find.byType(ConteTabHost).evaluate().isNotEmpty) {
        await untilThePanelPicturesLand(
          tester,
          tester.widget<ConteTabHost>(find.byType(ConteTabHost)).thumbnails!,
        );
      }
    }
    pointer.expectClean(targets: 150, lit: 70);
  });
}
