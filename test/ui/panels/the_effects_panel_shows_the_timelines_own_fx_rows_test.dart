import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/screens_left_of_the_engine.dart';
import '../../helpers/rail_group_button.dart';

/// 🗣️I-199 (유저 2026-12-09): an AE-like effects panel whose fx are the
/// timeline's — the same members, the same operation. -Q1: 「같은 행을
/// 세로로 넓게 — 패널은 「다른 자리」일 뿐」.
void main() {
  // The blur it adds is laid by the engine for the frame it shows.
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  Finder key(String keyValue) => find.byKey(ValueKey<String>(keyValue));

  Future<void> pressFound(WidgetTester tester, Finder found) async {
    final target = found.first;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  /// The lane ids of the label rows keyed under [prefix], top to bottom.
  List<String> laneIdsDown(WidgetTester tester, String prefix) {
    final rows = <({double top, String laneId})>[];
    for (final element in find
        .byWidgetPredicate((widget) {
          final key = widget.key;
          return key is ValueKey<String> && key.value.startsWith(prefix);
        })
        .evaluate()) {
      final key = (element.widget.key! as ValueKey<String>).value;
      final box = element.renderObject! as RenderBox;
      rows.add((
        top: box.localToGlobal(Offset.zero).dy,
        laneId: key.substring(prefix.length),
      ));
    }
    rows.sort((a, b) => a.top.compareTo(b.top));
    return [for (final row in rows) row.laneId];
  }

  testWidgets('the effects panel lists the held row\'s fx rows — the '
      'timeline\'s own, in its order — and a twirl or a switch pressed there '
      'is the timeline\'s', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    final layer = session.activeLayer!.id.value;

    await tester.tap(railGroupButton('rail-R4'));
    await tester.pumpAndSettle();
    await pressFound(tester, key('panel-tab-${EditorWorkspace.effectsTabId}'));

    // The panel's Fx is the bar's: its menu adds to the held row.
    await pressFound(tester, key('effects-panel-fx-button'));
    await pressFound(tester, key('add-effect-blur'));
    expect(session.activeLayer!.effects, hasLength(1));

    String panelPrefix() => 'effects-lane-label-$layer-';
    String timelinePrefix() => 'timeline-lane-label-$layer-';
    final panel = laneIdsDown(tester, panelPrefix());
    expect(
      panel,
      containsAll(<String>['transform-group']),
      reason: 'the row\'s Transform, as the rail opens it',
    );
    final fxHeader = panel.firstWhere((laneId) => laneId.startsWith('fx'));
    expect(
      panel,
      laneIdsDown(tester, timelinePrefix()),
      reason: '「같은 행」 — the rows the timeline opens under the row, in '
          'its order',
    );

    // A twirl pressed in the panel folds the group — an effect added opens
    // its own — on the timeline too.
    await pressFound(
      tester,
      find.named('effects-lane-group-toggle-$layer-$fxHeader'),
    );
    final folded = laneIdsDown(tester, panelPrefix());
    expect(folded.length, lessThan(panel.length),
        reason: 'the group\'s members leave from under its header');
    expect(folded, laneIdsDown(tester, timelinePrefix()));

    // And its switch is the effect's.
    await pressFound(
      tester,
      find.named('effects-lane-group-fx-$layer-$fxHeader'),
    );
    expect(session.activeLayer!.effects.single.enabled, isFalse);
  });
}
