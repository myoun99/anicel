import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/timeline_row_address.dart'
    show LayerRowAddress;
import 'package:anicel/src/models/track_camera_row.dart'
    show trackCameraRowId;
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/panel_picture_paint.dart' show panelBandHeight;
import 'package:anicel/src/ui/storyboard_cut_blocks_painter.dart'
    show StoryboardCutBandWash;
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineHoverLift;
import 'package:anicel/src/ui/timeline/timeline_frame_hover.dart'
    show TimelineHoverWash;
import 'package:anicel/src/ui/widgets/hover_wash.dart' show Wash;

import '../../helpers/storyboard_host.dart' show pumpStoryboardHostOn;
import '../storyboard_cut_block_probe.dart';

/// The cut row's hover — the block under the pointer, none once it leaves —
/// read off the panel's one hover over its frames (`HeldHoverRegion`,
/// I-211-Q1): its band ground wears the stood cut's wash, over the row
/// (F-657-Q2, `storyboardCutWashOn`).
void main() {
  testWidgets('🚨the cut block under the pointer wears the stood cut\'s wash '
      'on its band ground alone, and none once the pointer leaves the row', (
    tester,
  ) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    // Stood on the camera row: the V row's cut is not stood on.
    s.standOnRow(
      LayerRowAddress(
        trackCameraRowId(s.repository.requireProject().tracks.first.id),
      ),
      panel: WorkingPanel.storyboard,
      globalFrameIndex: 0,
    );
    await pumpStoryboardHostOn(tester, s);
    final cut = s.requireActiveCut.id.value;
    final block = cutBlockScreenRect(tester, cut);
    expect(
      standingCutWash(tester),
      isNull,
      reason: '⛔전제: not stood on — its bands rest',
    );
    expect(hoverWashOnScreen(tester), isNull, reason: '⛔전제: no hover');

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: block.bottomRight + const Offset(0, 300));
    await mouse.moveTo(block.center);
    await tester.pump();
    final hovered = hoverWashOnScreen(tester);
    expect(hovered, isNotNull);
    expect(washLiesOverCut(tester, hovered!.rect, cut), isTrue);
    final ground = (hovered.decoration as StoryboardCutBandWash).ground;
    bool covers(Offset onScreen) => ground.any(
      (rect) => rect.contains(onScreen - hovered.rect.topLeft),
    );
    expect(
      covers(Offset(block.center.dx, block.top + panelBandHeight / 2)),
      isTrue,
      reason: 'its name\'s band',
    );
    expect(
      covers(Offset(block.center.dx, block.bottom - panelBandHeight / 2)),
      isTrue,
      reason: 'its length\'s band',
    );
    expect(
      covers(block.center),
      isFalse,
      reason: '「썸네일 제외한 띠 부분」 — never its pictures',
    );

    await mouse.moveTo(block.bottomRight + const Offset(0, 300));
    await tester.pump();
    expect(hoverWashOnScreen(tester), isNull);
  });

  testWidgets('🚨past the cut, the V row\'s gap wears the hover\'s lift, a '
      'cell\'s square, and the cut none; where you stand, nothing more', (
    tester,
  ) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final track = s.repository.requireProject().tracks.first.id;
    s.standOnRow(
      LayerRowAddress(trackCameraRowId(track)),
      panel: WorkingPanel.storyboard,
      globalFrameIndex: 0,
    );
    await pumpStoryboardHostOn(tester, s);
    final cut = s.requireActiveCut.id.value;
    final block = cutBlockScreenRect(tester, cut);
    final hoverWash = find.byType(TimelineHoverWash);
    Wash? washed() {
      final wash = tester.widget<TimelineHoverWash>(hoverWash);
      final at = wash.hover.value;
      return at == null ? null : wash.washOf(at);
    }

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: block.bottomRight + const Offset(0, 300));
    await mouse.moveTo(Offset(block.right + 40, block.center.dy));
    await tester.pump();
    final gap = washed();
    expect(gap, isNotNull, reason: '⛔전제: frames past the cut');
    expect(
      (gap!.decoration as BoxDecoration).color,
      timelineHoverLift(
        Theme.of(tester.element(hoverWash)).colorScheme,
      ),
    );
    final square = gap.rect.shift(tester.getTopLeft(hoverWash));
    expect(square.top, moreOrLessEquals(block.top, epsilon: 0.5));
    expect(square.bottom, moreOrLessEquals(block.bottom, epsilon: 0.5));
    expect(square.left, greaterThanOrEqualTo(block.right - 0.5));
    expect(
      square.width,
      lessThan(block.width),
      reason: 'a cell, not a run of them',
    );

    final camera = tester.getRect(
      find.byKey(ValueKey<String>('storyboard-camera-row-${track.value}')),
    );
    await mouse.moveTo(Offset(camera.left + 2, camera.center.dy));
    await tester.pump();
    expect(
      tester.widget<TimelineHoverWash>(hoverWash).hover.value,
      isNotNull,
      reason: '⛔전제: hovered',
    );
    expect(washed(), isNull, reason: '「서있는곳이면 … 중첩안됨」');
  });
}
