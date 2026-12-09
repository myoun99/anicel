import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/timeline_id.dart';
import 'package:anicel/src/ui/session/panel_view_memory.dart';

/// Each timeline keeps the conte's zoom of its own (🗣️H78, 유저 2026-11-24
/// 「타임라인별로 스크롤상태, 줌상태 별도기억」), kept as its axes are: what a
/// save writes, and what tells of a step.
void main() {
  late TimelineId open;
  late PanelViewMemory views;

  setUp(() {
    open = const TimelineId('one');
    views = PanelViewMemory(cut: () => null, timeline: () => open);
  });
  tearDown(() => views.dispose());

  test('a save writes the conte zoom of each timeline zoomed away from the '
      'default — one put back at it writes nothing, and opens at the '
      'default as one never zoomed does', () {
    views.storyboardPixelsPerFrame.value = 3.5;
    open = const TimelineId('two');
    views.storyboardPixelsPerFrame.value = 6;
    views.storyboardPixelsPerFrame.value =
        PanelViewMemory.defaultStoryboardPixelsPerFrame;

    expect(views.conteZooms, {'one': 3.5});
  });

  test('any timeline\'s conte zoom moving is told — the zoom of a timeline '
      'opened after the listener bound too (the folded row hears it)', () {
    var told = 0;
    views.storyboardZoomChanges.addListener(() => told += 1);
    open = const TimelineId('two');

    views.storyboardPixelsPerFrame.value = 6;

    expect(told, 1);
  });
}
