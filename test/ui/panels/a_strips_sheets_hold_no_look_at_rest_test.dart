import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/live_sheet.dart';
import 'package:anicel/src/ui/widgets/press_face.dart';
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';

import '../../helpers/lifting_buttons.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/test_window.dart';

/// The sheets of the strips no dock holds — the two tool strips and the top
/// strip — on the real workspace: what they hold while no pointer is on a
/// strip, and which of its buttons stands off them. What a pointer lights on
/// them is `pointer_sweep.dart`'s.
const _away = Offset(800, 500);

void main() {
  setUp(() {
    StillRaster.debugCachePaysOverride = true;
    // Where the still images run, the bakes paint through (Impeller).
    StaticRaster.debugCapturePaysOverride = false;
  });

  tearDown(() {
    StillRaster.debugCachePaysOverride = null;
    StaticRaster.debugCapturePaysOverride = null;
  });

  Future<void> frames(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i += 1) {
      tester.binding.scheduleFrame();
      await tester.pump();
    }
  }

  Future<TestGesture> pumpPage(WidgetTester tester) async {
    openTestWindow(tester, const Size(1600, 1000));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: _away);
    addTearDown(mouse.removePointer);
    // One region is taken a frame.
    await frames(tester, 30);
    return mouse;
  }

  /// The filled faces standing on [looks] — whose insides a sheet holds at
  /// rest (Q3 of card a-hover-in-a-capsule-or-a-dock-takes-the-regions-
  /// image-again: the shown project's tab, an outlined button).
  int filledOn(LiveLooks looks) => {
    for (final element in find.byWidgetPredicate((_) => true).evaluate())
      if (element.renderObject case final PressFace face
          when face.debugLaysOnSheet &&
              !face.debugState.hovered &&
              face.debugStateLayer?.color != null &&
              identical(LiveSheet.underOf(element), looks))
        face,
  }.length;

  testWidgets('🎯a strip no pointer is on has no look laid but the insides '
      'of its filled faces — its sheets ask no more of a frame', (
    tester,
  ) async {
    final mouse = await pumpPage(tester);
    final onStrips = [
      for (final face
          in find.byType(RailGlyphButton, skipOffstage: true).evaluate())
        if ((face.renderObject! as PressFace).debugLaysOnSheet) face,
    ];
    expect(onStrips.length, greaterThan(12), reason: 'the strips hold tools');
    int laidAround(Element face) =>
        LiveSheet.underOf(face)!.debugLaid -
        filledOn(LiveSheet.underOf(face)!) +
        LiveSheet.overOf(face)!.debugLaid;
    expect(
      filledOn(
        LiveSheet.underOf(
          tester.element(find.byKey(const ValueKey<String>('project-tab-0'))),
        )!,
      ),
      greaterThanOrEqualTo(1),
      reason: '⛔전제: the shown tab is filled',
    );
    for (final face in onStrips) {
      expect(laidAround(face), 0, reason: 'at rest');
    }

    // The count sees a look: one under the face a pointer is on.
    final tool = onStrips.first;
    final box = tool.renderObject! as RenderBox;
    await mouse.moveTo(box.localToGlobal(box.size.center(Offset.zero)));
    await frames(tester, 2);
    expect(laidAround(tool), 1);

    await mouse.moveTo(_away);
    await frames(tester, 2);
    for (final face in onStrips) {
      expect(laidAround(face), 0, reason: 'the pointer left');
    }
  });

  testWidgets('a button offered a thing in flight paints itself, under the '
      'outline it is offered with', (tester) async {
    await pumpPage(tester);
    final button = railGroupButton(EditorWorkspace.leftGroupId);
    final offered = railGroupButton(
      EditorWorkspace.railGroupId(right: true, slot: 6),
    );
    expect(offered, findsNothing, reason: 'an empty slot shows for a carry');
    expect(LiveSheet.overOf(tester.element(liftIn(button))), isNotNull);

    final lift = await tester.startGesture(tester.getCenter(button));
    await tester.pump(const Duration(milliseconds: 20));
    await lift.moveBy(const Offset(30, 0));
    await tester.pump();
    // The outline lies over the button: a look on the sheet over the
    // strip would lie over the outline.
    expect(
      tester.renderObject<PressFace>(offered).debugLaysOnSheet,
      isFalse,
    );
    // What is carried is offered nothing, and is on its strip's sheet yet.
    expect(LiveSheet.overOf(tester.element(liftIn(button))), isNotNull);
    await lift.up();
    await tester.pumpAndSettle();
  });
}
