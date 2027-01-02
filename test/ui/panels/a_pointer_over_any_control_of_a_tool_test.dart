import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pointer_sweep.dart';
import '../../helpers/rail_group_button.dart';

/// Each tool's library, and its settings beside it ([PointerSweep]).
void main() {
  PointerSweep.register();

  for (final tools in const [
    ['eraser', 'eyedropper', 'fill', 'text', 'shape'],
    ['guide', 'select', 'move', 'cut'],
  ]) {
    testWidgets('🎯a pointer going onto any control of ${tools.join(', ')} '
        'leaves every region drawn from its image, and lights it where it '
        'stands', (tester) async {
      final pointer = await PointerSweep.ofTheApp(tester);
      pointer.leaveWhatStands();
      await pointer.press(railGroupButton(toolSettingsGroupId));
      for (final tool in tools) {
        await pointer.press(PointerSweep.keyed('tool-$tool-button'));
        if (tool == 'guide') {
          await pointer.press(PointerSweep.keyed('guide-add-symmetry'));
        }
        await pointer.over('the $tool');
      }
      pointer.expectClean(targets: 90, lit: 25);
    });
  }
}
