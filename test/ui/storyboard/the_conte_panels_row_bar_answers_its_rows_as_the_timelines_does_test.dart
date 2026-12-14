import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/timeline/timeline_vertical_scrollbar_rail.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar_lane.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️F-659 (유저 2026-12-06): 「콘티패널의 콘티레이어 fx펼쳐서 변형같은거
/// 펼치면 콘티패널 세로스크롤바 고장남. 또 무슨 사본이 존재하는건지」 ·
/// 「타임라인패널은 문제없음」 — the bar beside the rows says the rows as
/// they stand after every hand that changes how tall they are, on the
/// conte panel as on the timeline: the thumb as long as the view is of
/// the rows, and dragged, it scrolls them.
///
/// ↩️The conte panel told its bar the rows were as tall as the view. The
/// bar looks at the scroll again only when it is built, and is built again
/// when what it is told changes — so rows grown under a still scroll left
/// it a full lane that scrolled nothing.
Project _project() => Project(
  id: const ProjectId('bar'),
  name: 'Bar',
  createdAt: DateTime.utc(2026, 12, 8),
  tracks: [
    Track(
      id: const TrackId('t'),
      name: 'V',
      cuts: [
        for (final id in ['a', 'b'])
          Cut(
            id: CutId(id),
            name: id,
            duration: 12,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              Layer(
                id: LayerId('$id-conte'),
                name: '$id conte',
                kind: LayerKind.storyboard,
                frames: [Frame(id: FrameId('$id-p'), duration: 1)],
                timeline: {
                  0: TimelineExposure.drawing(FrameId('$id-p'), length: 12),
                },
              ),
            ],
          ),
      ],
    ),
  ],
);

/// A panel: how it opens at [height], and its bar.
typedef _Panel = ({
  String name,
  Future<void> Function(WidgetTester tester, double height) open,
  String bar,
});

final List<_Panel> _panels = [
  (
    name: 'timeline',
    open: (tester, height) =>
        pumpTimelineHost(tester, _project(), surface: Size(1400, height)),
    bar: 'timeline-vertical-scrollbar',
  ),
  (
    name: 'conte panel',
    open: (tester, height) =>
        pumpStoryboardHost(tester, _project(), surface: Size(1500, height)),
    bar: 'storyboard-vertical-scrollbar',
  ),
];

void main() {
  for (final panel in _panels) {
    testWidgets('🚨on the ${panel.name}, the bar says the rows after each '
        'hand that changes how tall they are, and its thumb scrolls them', (
      tester,
    ) async {
      await panel.open(tester, 220);
      final bar = find.byKey(ValueKey<String>(panel.bar));
      final position = tester
          .widget<TimelineVerticalScrollbarRail>(bar)
          .controller
          .position;

      void expectTheBarSaysTheRows(String why) {
        final lane = tester.getRect(
          find.descendant(
            of: bar,
            matching: find.byKey(
              const ValueKey<String>('timeline-vertical-scrollbar-track'),
            ),
          ),
        );
        final thumbFound = find.descendant(
          of: bar,
          matching: find.byKey(
            const ValueKey<String>('timeline-vertical-scrollbar-thumb'),
          ),
        );
        // Rows that fit: the thumb fills the lane (🗣️F-697, 유저 2026-12-12
        // 「타임라인/콘티패널의 스크롤바만 예외로 안차도 항상 보이도록」).
        // ↩️F-692 left it empty (12-10 to 12-12).
        if (position.maxScrollExtent == 0) {
          expect(lane.height, greaterThan(0), reason: '$why: the lane');
          expect(
            tester.getRect(thumbFound).height,
            moreOrLessEquals(lane.height, epsilon: 0.5),
            reason: '$why: nothing to scroll, and the thumb stands',
          );
          return;
        }
        final thumb = tester.getRect(thumbFound);
        final view = position.viewportDimension;
        final rows = view + position.maxScrollExtent;
        expect(
          thumb.height,
          moreOrLessEquals(
            (view / rows * lane.height)
                .clamp(AppScrollbarThumb.minimum, lane.height)
                .toDouble(),
            epsilon: 0.5,
          ),
          reason: '$why: the thumb is as long as the view is of the rows',
        );
      }

      Future<void> press(String part) async {
        final found = find.namedWhere((name) => name.contains(part)).first;
        await tester.ensureVisible(found);
        await tester.pumpAndSettle();
        await tester.tap(found);
        await tester.pumpAndSettle();
      }

      expectTheBarSaysTheRows('before anything');
      final before = position.maxScrollExtent;

      await press('lane-toggle');
      await press('lane-group-toggle');
      expect(
        position.maxScrollExtent,
        greaterThan(before),
        reason: '⛔premise: the transform group made the rows taller',
      );
      expectTheBarSaysTheRows('fx twirled down, the transform group open');

      final open = position.maxScrollExtent;
      await press('big-row');
      expect(
        position.maxScrollExtent,
        greaterThan(open),
        reason: '⛔premise: made big, its row grew',
      );
      expectTheBarSaysTheRows('its row made big');

      final grown = position.maxScrollExtent;
      await press('lane-group-toggle');
      expect(
        position.maxScrollExtent,
        lessThan(grown),
        reason: '⛔premise: shut, the group made them shorter',
      );
      expectTheBarSaysTheRows('the transform group shut again');

      await press('lane-group-toggle');
      expectTheBarSaysTheRows('the transform group opened once more');
      position.jumpTo(0);
      await tester.pumpAndSettle();
      final thumb = tester.getRect(
        find.descendant(
          of: bar,
          matching: find.byKey(
            const ValueKey<String>('timeline-vertical-scrollbar-thumb'),
          ),
        ),
      );
      final hand = await tester.startGesture(
        thumb.center,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      for (var step = 0; step < 4; step += 1) {
        await hand.moveBy(const Offset(0, 10));
        await tester.pump();
      }
      await hand.up();
      await tester.pumpAndSettle();
      expect(
        position.pixels,
        greaterThan(0),
        reason: 'the thumb dragged down scrolls the rows',
      );
    });
  }
}
