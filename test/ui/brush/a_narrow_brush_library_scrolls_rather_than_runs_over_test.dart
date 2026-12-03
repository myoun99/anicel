import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_group.dart';
import 'package:anicel/src/models/brush_group_id.dart';
import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/models/brush_preset_id.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/ui/brush/brush_preset_panel.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/shortcuts/brush_actions.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart';
import 'package:anicel/src/ui/theme/app_scroll_behavior.dart';

/// 🚨Board the-brush-preset-row-runs-over-on-a-portrait-phone (12-03): on a
/// portrait phone the brush library stood 154 wide, and every brush cell's
/// row ran over by 29 — the named rail took 128, the list's lane 8, and a
/// cell got the other 8 of the 37 its bar, tip and gap take. The law the
/// card gave: nothing is cut — the cells wrap, or the panel scrolls, its bar
/// in view.
///
/// ★Now the body has a floor across — the rail and one cell at the least it
/// lays out at with nothing in it running over — and a panel narrower than
/// that scrolls sideways, as the media pool does.
void main() {
  const ink = BrushGroupId('ink');

  final presets = [
    for (var n = 0; n < 4; n++)
      BrushPreset(
        id: BrushPresetId('b$n'),
        name: 'Brush $n',
        groupId: ink,
        settings: BrushSettings(size: 10.0 + n),
      ),
  ];
  final groups = [const BrushGroup(id: ink, name: 'Ink')];

  Future<void> pumpAt(
    WidgetTester tester,
    double width, {
    EditorShortcutBindings? keys,
  }) {
    final panel = BrushPresetPanel(
      presets: presets,
      groups: groups,
      selectedPresetId: presets.first.id,
    );
    return tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const AppScrollBehavior(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              height: 400,
              child: keys == null
                  ? panel
                  : EditorShortcutScope(bindings: keys, child: panel),
            ),
          ),
        ),
      ),
    );
  }

  /// The body's sideways scroller — the outermost horizontal one.
  ScrollPosition sideways(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.right,
            )
            .first,
      )
      .position;

  testWidgets('🚨at the portrait phone\'s 154 no row runs over, and the panel '
      'scrolls sideways to what the cells need', (tester) async {
    await pumpAt(tester, 154);

    expect(tester.takeException(), isNull);
    expect(sideways(tester).maxScrollExtent, greaterThan(0));
  });

  testWidgets('a brush wearing a long chord after its name runs over by '
      'nothing at 154 either: the floor keeps the key its room', (
    tester,
  ) async {
    final keys = EditorShortcutBindings()
      ..setBrushActions(brushActionsOf(groups, presets));
    addTearDown(keys.dispose);
    keys.setActivators(
      brushPresetActionId(CanvasTool.brush, presets.first.id),
      const [
        SingleActivator(
          LogicalKeyboardKey.f12,
          control: true,
          alt: true,
          shift: true,
        ),
      ],
    );
    await pumpAt(tester, 154, keys: keys);

    expect(tester.takeException(), isNull);
    // The key stands whole inside its cell. ⚠️No overflow alone does not
    // say it: a cell left only its bar and tip hands the name's row no width
    // at all, and a row of no width paints nothing and reports nothing — the
    // key was there, laid out past the cell's edge, and unseen.
    final cell = tester.getRect(
      find.byKey(const ValueKey('brush-preset-entry-b0')),
    );
    final key = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('brush-preset-entry-b0')),
        matching: find.textContaining('F12'),
      ),
    );
    expect(key.left, greaterThanOrEqualTo(cell.left));
    expect(key.right, lessThanOrEqualTo(cell.right));
  });

  testWidgets('at the panel\'s own 260 nothing scrolls sideways — a panel '
      'that held its cells before stays as it was', (tester) async {
    await pumpAt(tester, 260);

    expect(tester.takeException(), isNull);
    expect(sideways(tester).maxScrollExtent, 0);
  });
}
