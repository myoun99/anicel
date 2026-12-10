import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_frame_range.dart'
    show TimelineFrameRangeSelection;
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_command_actions.dart'
    show createActiveInstance;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';
import 'timeline_cell_probe.dart';

/// 🗣️F-649 (유저 2026-12-04): 「타임라인패널에서 싱크행의 프레임블록
/// 우클릭하고 행전체선택하면 작동안함. 프레임알약버튼의 행전체선택은
/// 작동하는데. 사본인가?」 — no copy: the press menu's 행 전체 선택 is the
/// frame pill's row, the same press. The menu's close (I-188-Q7) let go the
/// band that row had just selected — on every row, not the synced one
/// alone. A band a row of the menu began is that row's work and stays; of
/// the one the menu was opened over, only one its press made goes
/// (🗣️F-676, a_held_or_right_clicked_row_opens_its_press_menu_test).
void main() {
  /// A drawing row with cels at frames 0 and 3, and a rider beside it in
  /// [mode] — a free one given cels of its own at the same frames.
  Future<({EditorSessionManager s, LayerId drawing, LayerId rider})> pumpRows(
    WidgetTester tester,
    AttachedMode mode,
  ) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final drawing = s.activeLayerId!;
    void celsAt0And3() {
      for (final frame in const [0, 3]) {
        s.selectFrameIndex(frame);
        createActiveInstance(s);
      }
    }

    celsAt0And3();
    s.folders.addAttachedLayer(AttachedPlacement.below, mode: mode);
    final rider = s.layers
        .firstWhere((layer) => layer.attachedToLayerId == drawing)
        .id;
    if (mode == AttachedMode.free) {
      s.selectLayer(rider);
      celsAt0And3();
    }
    s.selectLayer(drawing);
    s.selectFrameIndex(0);
    await pumpTimelineHostOn(tester, s);
    return (s: s, drawing: drawing, rider: rider);
  }

  Future<void> pressTheRow(WidgetTester tester) async {
    await tester.tap(_menuRow('select-row-span-button'));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<PanelFlyoutItem>), findsNothing);
  }

  /// The band the frame pill's 행 전체 선택 gives, standing on [row] — let go
  /// again after.
  Future<TimelineFrameRangeSelection?> thePillsBand(
    WidgetTester tester,
    EditorSessionManager s,
    LayerId row,
  ) async {
    s.selectLayer(row);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-frame-menu-button')),
    );
    await tester.pumpAndSettle();
    await pressTheRow(tester);
    final band = s.frameRangeSelection.value;
    s.clearTimelineSelections();
    await tester.pumpAndSettle();
    return band;
  }

  for (final (name, mode, onRider) in const [
    ('a drawing row', AttachedMode.synced, false),
    ('a synced rider', AttachedMode.synced, true),
    ('a free rider', AttachedMode.free, true),
  ]) {
    testWidgets('on $name, 행 전체 선택 from the frame\'s press menu leaves the '
        'band the pill\'s leaves', (tester) async {
      final (:s, :drawing, :rider) = await pumpRows(tester, mode);
      final row = onRider ? rider : drawing;
      final pills = await thePillsBand(tester, s, row);
      expect(pills, isNotNull, reason: '⛔premise: the pill selects the row');

      await _rightClick(tester, timelineCellCenter(tester, row.value, 0));
      await pressTheRow(tester);

      expect(s.frameRangeSelection.value, pills);
    });
  }

  testWidgets('on the conte\'s S row, 행 전체 선택 from the frame\'s press menu '
      'leaves the row\'s whole span', (tester) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final se = s.activeTrack.seLayers.first;
    final drawing = s.activeLayerId!;
    s.selectLayer(se.id);
    s.selectFrameIndex(2);
    s.seEntries.createSeEntryAtCurrentFrame(name: 'boom', lengthFrames: 3);
    s.selectLayer(drawing);
    await pumpStoryboardHostOn(
      tester,
      s,
      surface: const Size(1600, 900),
      pixelsPerFrame: 12,
    );
    final sRow = find.byKey(ValueKey<String>('storyboard-se-press-${se.id}'));

    // Frame 2½, inside the sound.
    await _rightClick(tester, tester.getTopLeft(sRow) + const Offset(30, 8));
    await pressTheRow(tester);

    final band = s.trackFrameRangeSelection.value;
    expect(band?.anchorRow, LayerRowAddress(se.id));
    expect((band?.startFrame, band?.endFrameExclusive), (2, 5));
  });
}

/// ⚠️The mouse taken away after: a test has one mouse, and a hover after
/// the click would be a second one.
Future<void> _rightClick(WidgetTester tester, Offset at) async {
  final hand = await tester.startGesture(
    at,
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await tester.pump();
  await hand.up();
  await hand.removePointer();
  await tester.pumpAndSettle();
}

Finder _menuRow(String key) => find.byWidgetPredicate(
  (widget) =>
      widget is PopupMenuItem<PanelFlyoutItem> &&
      widget.key == ValueKey<String>(key),
);
