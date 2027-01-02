import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/widgets/face_well.dart';
import 'package:anicel/src/ui/widgets/group_tab.dart';
import 'package:anicel/src/ui/widgets/lit_band.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';
import 'package:anicel/src/ui/widgets/setting_source_button.dart';

import '../../helpers/pointer_sweep.dart';
import '../../helpers/rail_group_button.dart';

/// What the sweep over every control does not ask of a plate: what stands on
/// one may cover its hover whole (`PointerSweep`). Of those nothing covers,
/// one of each kind is lit here.
void main() {
  PointerSweep.register();

  testWidgets('a control not chosen is seen lit where it stands: a brush, a '
      'group\'s tab, a setting\'s source, a pill, a list\'s row, a size, an '
      'onion skin\'s number, the edge beside the timeline\'s names, the '
      'legend\'s heading, the ruler\'s corner, the tab of a project behind', (
    tester,
  ) async {
    final pointer = await PointerSweep.ofTheApp(tester);
    Finder keyed(String key) => PointerSweep.keyed(key);

    /// What of [found] is on screen, within the region it stands in — not
    /// one scrolled out of it.
    List<RenderBox> shownOf(Finder found) => [
      for (final element in found.evaluate())
        if (element.renderObject case final RenderBox box when box.attached)
          if (PointerSweep.placeOf(box).center case final middle
              when (Offset.zero & tester.view.physicalSize).contains(
                middle * tester.view.devicePixelRatio,
              ))
            if (PointerSweep.regionOf(box) case final region?
                when region.debugLabel.startsWith('dock:') &&
                    PointerSweep.placeOf(region).contains(middle))
              box,
    ];

    /// The hover of each of [faces] is seen where it stands.
    Future<void> light(Iterable<RenderBox> faces) async {
      for (final face in faces) {
        final box = PointerSweep.placeOf(face);
        final inside = box.shortestSide > 6 ? box.deflate(2) : box;
        await pointer.mouse.moveTo(PointerSweep.away);
        // …and a tooltip over it shut.
        await tester.pumpAndSettle();
        final rest = await pointer.shotOf(inside);
        await pointer.mouse.moveTo(box.center);
        await pointer.frames(3);
        expect(
          (await pointer.shotOf(inside)).changedFrom(rest),
          // A face lights but for its words, set in the app's faces
          // ([PointerSweep.register]): 🔬on Windows 85 % of an onion skin's
          // number, 88 % of a brush, 95 % of a size preset (2026-11-30).
          // ↩️The line was a sixth of the inside, set by a number in the
          // test font — a block that left its hover a quarter.
          greaterThan(1 / 2),
          reason: 'the hover of ${PointerSweep.named(face)} at $box is seen',
        );
      }
    }

    // 🗣️유저 2026-11-25, card a-hover-in-a-capsule-or-a-dock-takes-the-
    // regions-image-again-Q2: 「투명 판으로 — 선택된 칸만 호버가 숨는다」.
    final unheld = [
      for (final brush in shownOf(
        find.byWidgetPredicate(
          (widget) =>
              PointerSweep.keyOf(widget).startsWith('brush-preset-chip-'),
        ),
      ))
        if (brush case RenderDecoratedBox(decoration: BoxDecoration())) brush,
    ];
    expect(unheld, isNotEmpty, reason: '⛔premise: one is not held');
    await light(unheld.take(1));

    // The wells of the library: the groups, down its left side.
    final groups = shownOf(find.byType(FaceWell));
    expect(
      find.byType(GroupTab).evaluate().length,
      allOf(greaterThan(2), groups.length),
      reason: '⛔premise: the wells read are the groups\' tabs',
    );
    await light(groups);
    await light(shownOf(find.byType(LitBand)));

    await pointer.press(railGroupButton(toolSettingsGroupId));
    for (final kind in const [SettingSourceButton, Pill]) {
      expect(find.byType(kind), findsWidgets, reason: '⛔premise: $kind');
    }
    await light([
      for (final well in shownOf(find.byType(FaceWell)))
        if (!groups.contains(well)) well,
    ]);
    await pointer.press(railGroupButton(toolSettingsGroupId));

    await pointer.press(railGroupButton('rail-L3'));
    final sizes = shownOf(
      find.byWidgetPredicate(
        (widget) => PointerSweep.keyOf(widget).startsWith('tool-size-preset-'),
      ),
    );
    expect(sizes, isNotEmpty, reason: '⛔premise: the sizes');
    await light(sizes.take(1));
    await pointer.press(railGroupButton('rail-L3'));

    await pointer.press(railGroupButton('rail-R4'));
    await pointer.press(keyed('panel-tab-onion-skin'));
    await light(shownOf(keyed('onion-peg-switch-before-1')));
    await pointer.press(railGroupButton('rail-R4'));

    await pointer.press(keyed('tool-select-button'));
    final rows = shownOf(
      find.descendant(
        of: find.byType(FaceWell),
        matching: find.byType(ListTile),
      ),
    );
    expect(rows.length, greaterThan(2), reason: '⛔premise: the shapes\' rows');
    await light(rows);

    for (final plate in const [
      'legend-heading',
      'timeline-time-display-toggle-button',
    ]) {
      expect(shownOf(keyed(plate)), hasLength(1), reason: '⛔premise: $plate');
      await light(shownOf(keyed(plate)));
    }

    // A second project: the first one's tab goes behind.
    for (final key in const ['top-strip-project-button', 'menu-file-new']) {
      await pointer.press(keyed(key));
    }
    await light([tester.renderObject<RenderBox>(keyed('project-tab-0'))]);
  });
}
