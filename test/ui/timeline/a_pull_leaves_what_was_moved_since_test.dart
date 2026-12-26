import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/timeline/timeline_scroll_offset_sync.dart';

/// 🚨THE PULL TO THE OFFSET A LAYOUT RESOLVED IS OF THE PLACE THAT LAYOUT SAW
/// ([TimelineScrollOffsetSync]): it waits for the frame's end, and so does
/// who stands the axis somewhere — the zoom fit at its start. ↩️The pull came
/// second and took the axis back (12-26).
void main() {
  late ScrollController controller;
  late TimelineScrollOffsetSync sync;

  Future<void> lay(WidgetTester tester) async {
    controller = ScrollController(initialScrollOffset: 300);
    addTearDown(controller.dispose);
    sync = TimelineScrollOffsetSync(controller, isMounted: () => true);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SingleChildScrollView(
          controller: controller,
          child: const SizedBox(height: 5000),
        ),
      ),
    );
  }

  void afterTheFrame(VoidCallback act) =>
      WidgetsBinding.instance.addPostFrameCallback((_) => act());

  testWidgets('a place nobody moved is pulled', (tester) async {
    await lay(tester);
    sync.synchronize(250);
    await tester.pump();
    expect(controller.offset, 250);

    sync.synchronize(200);
    await tester.pump();
    expect(controller.offset, 200, reason: 'and the next pull is a new one');
  });

  testWidgets('🎯one moved since the layout asked stands where it was put',
      (tester) async {
    await lay(tester);
    afterTheFrame(() => controller.jumpTo(0));
    sync.synchronize(250);
    await tester.pump();
    expect(controller.offset, 0);

    controller.jumpTo(300);
    sync.synchronize(250);
    await tester.pump();
    expect(controller.offset, 250, reason: 'a move before it asks is none');
  });

  testWidgets('of two asked in one frame the last is pulled to', (
    tester,
  ) async {
    await lay(tester);
    sync
      ..synchronize(250)
      ..synchronize(200);
    await tester.pump();
    expect(controller.offset, 200);
  });
}
