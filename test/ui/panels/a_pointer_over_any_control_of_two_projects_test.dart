import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pointer_sweep.dart';

/// The page of a second project, the first one's tab behind its own
/// ([PointerSweep]).
void main() {
  PointerSweep.register();

  testWidgets('🎯a pointer going onto any control of a second project leaves '
      'every region drawn from its image, and lights it where it stands', (
    tester,
  ) async {
    final pointer = await PointerSweep.ofTheApp(tester);
    pointer.leaveWhatStands();
    for (final key in const ['top-strip-project-button', 'menu-file-new']) {
      await pointer.press(PointerSweep.keyed(key));
    }
    await pointer.over('two projects');
    pointer.expectClean(targets: 150, lit: 80);
  });
}
