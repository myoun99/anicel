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
import 'package:anicel/src/ui/storyboard_cut_blocks_painter.dart'
    show storyboardCarriedWritingGround;
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineHoverLift;
import 'package:anicel/src/ui/timeline/timeline_frame_hover.dart'
    show TimelineHoverWash, TimelineWash;

import '../../helpers/storyboard_host.dart' show pumpStoryboardHostOn;
import '../storyboard_cut_block_probe.dart';

/// The cut row's hover — the block under the pointer, none once it leaves —
/// read off the panel's one hover over its frames (`HeldHoverRegion`,
/// I-211-Q1). Its bands wear the standing wash by it, as the cut you stand
/// on does (`StoryboardCutBlockVisual.wearsTheStandingWash`).
void main() {
  testWidgets('🚨the cut block under the pointer is the hovered one, its '
      'bands the stood cut\'s, and none is once the pointer leaves the row', (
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
    final resting = requireCutBlock(tester, cut);
    expect(resting.isHovered, isFalse);
    expect(
      resting.isStanding,
      isFalse,
      reason: '⛔전제: not stood on — its bands rest',
    );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: block.bottomRight + const Offset(0, 300));
    await mouse.moveTo(block.center);
    await tester.pump();
    final hovered = requireCutBlock(tester, cut);
    expect(hovered.isHovered, isTrue);
    expect(hovered.wearsTheStandingWash, isTrue);
    expect(
      storyboardCarriedWritingGround(hovered),
      isNot(storyboardCarriedWritingGround(resting)),
      reason: 'its bands take the wash',
    );

    await mouse.moveTo(block.bottomRight + const Offset(0, 300));
    await tester.pump();
    expect(requireCutBlock(tester, cut).isHovered, isFalse);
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
    TimelineWash? washed() {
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
    expect(requireCutBlock(tester, cut).isHovered, isFalse);
    expect(
      gap!.decoration.color,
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
