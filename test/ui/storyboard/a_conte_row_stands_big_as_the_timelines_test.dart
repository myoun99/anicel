import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/input/value_control_pointers.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart'
    show timelineBigRowRows;

import '../../helpers/named_finders.dart';
import '../../helpers/storyboard_host.dart';

/// 🗣️I-187-Q6 (유저 2026-12-02): 「단다 — 같은 버튼 · 같은 코드」 — the
/// conte panel's rows wear the timeline row's big-row button, and a row it
/// stands is three rows tall there too: its label, its strip and every row
/// under it, by the one set the timeline reads (`RailView.bigRowIds`).
void main() {
  setUp(debugClearValueControlPointers);
  tearDown(debugClearValueControlPointers);

  const trackId = TrackId('t1');

  // Cut a [0, 24), four frames of gap, then b [28, 52) — each with a conte
  // layer and a camera — over one SE row.
  Cut cutOf(String id, {int gap = 0}) => Cut(
    id: CutId(id),
    name: id,
    duration: 24,
    leadingGapFrames: gap,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: [
      Layer(
        id: LayerId('$id-conte'),
        name: 'Conte',
        kind: LayerKind.storyboard,
        frames: const [],
      ),
      Layer(
        id: LayerId('$id-cam'),
        name: 'Camera',
        kind: LayerKind.camera,
        frames: const [],
      ),
    ],
  );

  Future<EditorSessionManager> pumpRail(WidgetTester tester) =>
      pumpStoryboardHost(
        tester,
        Project(
          id: const ProjectId('big-conte'),
          name: 'Big conte',
          createdAt: DateTime.utc(2026, 12, 2),
          tracks: [
            Track(
              id: trackId,
              name: 'V1',
              cuts: [cutOf('a'), cutOf('b', gap: 4)],
              seLayers: [
                Layer(
                  id: const LayerId('s1'),
                  name: 'S1',
                  kind: LayerKind.se,
                  frames: const [],
                ),
              ],
            ),
          ],
        ),
        surface: const Size(1600, 900),
        pixelsPerFrame: 12,
      );

  Rect rectOfKey(WidgetTester tester, String key) =>
      tester.getRect(find.byKey(ValueKey<String>(key)));

  testWidgets('🚨the conte row\'s big-row button stands its label and its '
      'strip three rows tall, every cut\'s conte with it, and stands it '
      'back', (tester) async {
    final session = await pumpRail(tester);
    const label = 'storyboard-conte-label-t1';
    const strip = 'storyboard-conte-row-t1';
    final small = rectOfKey(tester, label);
    expect(
      rectOfKey(tester, strip).height,
      small.height,
      reason: '⛔전제: the label and its strip stand one height',
    );
    final button = find.descendant(
      of: find.byKey(const ValueKey<String>(label)),
      matching: find.namedWhere(
        (name) => name.startsWith('storyboard-big-row-'),
      ),
    );
    expect(button, findsOneWidget, reason: 'the timeline row\'s button');

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      session.railView.bigRowIds.value,
      containsAll(const [LayerId('a-conte'), LayerId('b-conte')]),
      reason: 'the head is one: every cut\'s conte stands with it',
    );
    final big = rectOfKey(tester, label);
    expect(big.height, small.height * timelineBigRowRows);
    expect(
      rectOfKey(tester, strip).height,
      big.height,
      reason: 'its strip stands with its label',
    );

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(session.railView.bigRowIds.value, isEmpty);
    expect(rectOfKey(tester, label).height, small.height);
  });

  // Every kind of head this rail draws: its label, its strip, and the
  // layers that stand it big.
  const transitionLabel = 'storyboard-transition-label-t1';
  const cameraLabel = 'storyboard-camera-label-t1';
  const conteLabel = 'storyboard-conte-label-t1';
  const seLabel = 'storyboard-se-label-t1-1';
  const labels = [transitionLabel, cameraLabel, conteLabel, seLabel];

  for (final (kind, label, strip) in const [
    ('transition', transitionLabel, 'storyboard-transition-row-t1'),
    ('camera', cameraLabel, 'storyboard-camera-row-t1'),
    ('SE', seLabel, 'storyboard-se-row-0-1'),
  ]) {
    testWidgets('a $kind row stood big elsewhere stands big here — its '
        'label, its strip, and the rows under it moved down', (tester) async {
      final session = await pumpRail(tester);
      final track = session.repository.requireProject().tracks.first;
      final small = rectOfKey(tester, label);
      final topsBefore = {
        for (final key in labels) key: rectOfKey(tester, key).top,
      };

      session.railView.bigRowIds.value = switch (kind) {
        'transition' => {track.transitionLayer.id},
        'camera' => {const LayerId('a-cam'), const LayerId('b-cam')},
        _ => {const LayerId('s1')},
      };
      await tester.pumpAndSettle();

      final big = rectOfKey(tester, label);
      expect(big.height, small.height * timelineBigRowRows);
      expect(
        rectOfKey(tester, strip).height,
        big.height,
        reason: 'its strip stands with its label',
      );
      for (final other in labels) {
        final before = topsBefore[other]!;
        expect(
          rectOfKey(tester, other).top,
          before > small.top ? before + big.height - small.height : before,
          reason: '$other: the rows under it moved down by what it grew, '
              'the rows over it stayed',
        );
      }
    });
  }

  testWidgets('🚨the button is a swipe column here too: a drag down from the '
      'top head\'s button stands the rows it crosses', (tester) async {
    await pumpRail(tester);
    final inOrder = [...labels]
      ..sort(
        (a, b) =>
            rectOfKey(tester, a).top.compareTo(rectOfKey(tester, b).top),
      );
    final crossed = inOrder.take(3).toList();
    final small = {
      for (final key in crossed) key: rectOfKey(tester, key).height,
    };
    final start = tester.getCenter(
      find.descendant(
        of: find.byKey(ValueKey<String>(inOrder.first)),
        matching: find.namedWhere(
          (name) => name.startsWith('storyboard-big-row-'),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 16));
    // Each row it stands grows under the finger: the finger is walked to
    // the next row's own middle, read as it stands then.
    for (final next in crossed.skip(1)) {
      final target = tester.getCenter(find.byKey(ValueKey<String>(next)));
      await gesture.moveTo(Offset(start.dx, target.dy));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    // ⚠️Not a count of the set: one head stands every cut's layer, so the
    // row it started on alone stands more than one id.
    for (final key in crossed) {
      expect(
        rectOfKey(tester, key).height,
        small[key]! * timelineBigRowRows,
        reason: '$key: the swipe stood every row it crossed',
      );
    }
  });
}
