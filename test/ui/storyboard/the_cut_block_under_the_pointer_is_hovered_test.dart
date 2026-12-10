import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/storyboard_host.dart' show pumpStoryboardHostOn;
import '../storyboard_cut_block_probe.dart';

/// The cut row's hover — the block under the pointer, none once it leaves —
/// by the one region the big rows' blocks follow the pointer with too
/// (`BlockHoverRegion`, F-667). Its plate turns grey by it
/// (`storyboardCutBlockBackgroundColor`).
void main() {
  testWidgets('🚨the cut block under the pointer is the hovered one, and '
      'none is once the pointer leaves the row', (tester) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    await pumpStoryboardHostOn(tester, s);
    final cut = s.requireActiveCut.id.value;
    final block = cutBlockScreenRect(tester, cut);
    expect(requireCutBlock(tester, cut).isHovered, isFalse);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: block.bottomRight + const Offset(0, 300));
    await mouse.moveTo(block.center);
    await tester.pump();
    expect(requireCutBlock(tester, cut).isHovered, isTrue);

    await mouse.moveTo(block.bottomRight + const Offset(0, 300));
    await tester.pump();
    expect(requireCutBlock(tester, cut).isHovered, isFalse);
  });
}
