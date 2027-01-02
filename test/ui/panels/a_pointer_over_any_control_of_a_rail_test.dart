import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/editor_workspace.dart';

import '../../helpers/pointer_sweep.dart';
import '../../helpers/rail_group_button.dart';

/// Each rail's groups, one open at a time, and each tab of them
/// ([PointerSweep]).
void main() {
  PointerSweep.register();

  for (final right in const [false, true]) {
    testWidgets('🎯a pointer going onto any control of a panel on the '
        '${right ? 'right' : 'left'} leaves every region drawn from its image, '
        'and lights it where it stands', (tester) async {
      final pointer = await PointerSweep.ofTheApp(tester);
      pointer.leaveWhatStands();
      for (var slot = 1; slot <= EditorWorkspace.railSlots; slot += 1) {
        final rail = EditorWorkspace.railGroupId(right: right, slot: slot);
        final button = railGroupButton(rail);
        if (button.evaluate().isEmpty) {
          continue;
        }
        final stood = PointerSweep.stillRegions().any(
          (region) => region.debugLabel == 'dock:$rail',
        );
        if (!stood) {
          await pointer.press(button);
        }
        final tabs = [
          for (final tab
              in find
                  .byWidgetPredicate(
                    (widget) => switch (PointerSweep.keyOf(widget)) {
                      final key =>
                        key.startsWith('panel-tab-') &&
                            !key.startsWith('panel-tab-overflow'),
                    },
                  )
                  .evaluate())
            if (PointerSweep.regionOf(tab.renderObject!)?.debugLabel ==
                'dock:$rail')
              PointerSweep.keyOf(tab.widget),
        ];
        expect(tabs, isNotEmpty, reason: '⛔premise: $rail stands open');
        for (final tab in tabs) {
          await pointer.press(PointerSweep.keyed(tab));
          await pointer.over('$rail, $tab');
        }
        if (!stood) {
          await pointer.press(button);
        }
      }
      pointer.expectClean(targets: 60, lit: 10);
    });
  }
}
