import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pointer_sweep.dart';
import '../../helpers/shared_pill.dart';

/// The page as it opens ([PointerSweep]); a rail's panels, the tools and the
/// bottom's are each a file of their own beside this.
void main() {
  PointerSweep.register();

  testWidgets('🎯a pointer going onto any control of the page as it opens '
      'leaves every region drawn from its image, and lights it where it '
      'stands', (tester) async {
    final pointer = await PointerSweep.ofTheApp(tester);
    await pointer.over('the page as it opens');
    await openSharedPill(tester);
    await pointer.over('the shared pill');
    pointer.expectClean(targets: 200, lit: 100);
  });
}
