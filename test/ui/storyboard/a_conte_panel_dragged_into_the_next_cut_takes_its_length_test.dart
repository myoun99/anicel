import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/exposure_memo.dart';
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
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/storyboard_host.dart';
import '../storyboard_conte_row_probe.dart';

/// 🗣️I-73-cross-cut-sweep ② (유저 2026-12-01: 「다른컷끼리 콘티행 드래그로
/// 블록 이동한다던가 싹 다」) · Q1 (12-02 → a): 「블록이 옮겨 가고 컷 길이가
/// 따라간다」 — a panel dragged on the conte row past its cut's end goes on
/// into the next cut, which grows by its length as the cut it left shrinks.
const _track = 'line-track';

Layer _conte(String cut, int panels) => Layer(
  id: LayerId('$cut-conte'),
  name: 'conte',
  kind: LayerKind.storyboard,
  frames: [
    for (var index = 0; index < panels; index += 1)
      Frame(id: FrameId('$cut-$index'), duration: 1),
  ],
  timeline: {
    for (var index = 0; index < panels; index += 1)
      index * 5: TimelineExposure.drawing(FrameId('$cut-$index'), length: 5),
  },
);

/// Cut 1 covers [0,15) with three panels of five, its camera keyed on
/// [oneKeys]; cut 2 [15,25) with two.
Project _project({List<int> oneKeys = const []}) => Project(
  id: const ProjectId('line-project'),
  name: 'Line',
  createdAt: DateTime.utc(2026, 12, 2),
  tracks: [
    Track(
      id: const TrackId(_track),
      name: 'Video',
      cuts: [
        for (final (id, panels) in [('one', 3), ('two', 2)])
          Cut(
            id: CutId(id),
            name: id,
            duration: panels * 5,
            canvasSize: const CanvasSize(width: 640, height: 360),
            camera: CutCamera(
              keyframes: {
                if (id == 'one')
                  for (final frame in oneKeys)
                    frame: CameraPose(
                      center: CanvasPoint(x: 320.0 + frame, y: 180),
                    ),
              },
            ),
            layers: [_conte(id, panels)],
          ),
      ],
    ),
  ],
);

Cut _cut(EditorSessionManager session, String id) => session.repository
    .requireProject()
    .tracks
    .single
    .cuts
    .firstWhere((cut) => cut.id == CutId(id));

/// The cut's conte as `(start, cel)`, in its own frames.
List<(int, String)> _panels(EditorSessionManager session, String cut) => [
  for (final entry
      in _cut(session, cut).layers.single.timeline.entries)
    if (!entry.value.ghost) (entry.key, entry.value.frameId!.spelling),
];

void main() {
  double ppf(WidgetTester tester) =>
      tester.widget<StoryboardPanel>(find.byType(StoryboardPanel)).pixelsPerFrame;

  Offset at(WidgetTester tester, int frame) {
    final rect = conteRowRect(tester, _track);
    return Offset(rect.left + (frame + 0.5) * ppf(tester), rect.center.dy);
  }

  /// A mouse press on [from], moved [by] frames in two steps and held.
  Future<TestGesture> drag(WidgetTester tester, int from, int by) async {
    final gesture = await tester.startGesture(
      at(tester, from),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(Offset(by * ppf(tester) / 2, 0));
    await tester.pump();
    await gesture.moveBy(Offset(by * ppf(tester) / 2, 0));
    await tester.pump();
    return gesture;
  }

  /// The first panel of cut 1 selected and carried [by] frames from inside
  /// it, held there — cut 1's camera keyed on [oneKeys], the first panel of
  /// each of [cuts] written on under the id [written].
  Future<(EditorSessionManager, TestGesture)> carryFirst(
    WidgetTester tester,
    int by, {
    List<int> oneKeys = const [],
    String written = '',
    List<String> cuts = const ['one'],
  }) async {
    final session = await pumpStoryboardHost(
      tester,
      _project(oneKeys: oneKeys),
      surface: const Size(1900, 800),
    );
    for (final cut in cuts) {
      session.cutCommandCoordinator.updateExposureMemo(
        cutId: CutId(cut),
        layerId: LayerId('$cut-conte'),
        blockStartIndex: 0,
        memo: ExposureMemo(inkId: written),
      );
    }
    await (await drag(tester, 1, 2)).up();
    await tester.pumpAndSettle();
    final band = session.trackFrameRangeSelection.value;
    expect(
      (band?.startFrame, band?.endFrameExclusive),
      (0, 5),
      reason: '⛔전제: the band holds cut 1\'s first panel',
    );
    return (session, await drag(tester, 2, by));
  }

  testWidgets('🎯carried a frame past cut 1\'s end it joins cut 2, the two '
      'cuts\' lengths following it', (tester) async {
    final (session, gesture) = await carryFirst(tester, 11);

    final preview = session.dragPreview.value;
    expect(preview, isA<BlockMoveDragPreview>());
    expect(
      cutsReLaidBy(preview)?.previewDurations,
      {const CutId('one'): 10, const CutId('two'): 15},
      reason: 'the cuts follow under the hand, not on release',
    );

    await gesture.up();
    await tester.pumpAndSettle();

    expect(_panels(session, 'one'), [(0, 'one-1'), (5, 'one-2')]);
    expect(_cut(session, 'one').duration, 10);
    expect(_panels(session, 'two'), [(0, 'one-0'), (5, 'two-0'), (10, 'two-1')]);
    expect(_cut(session, 'two').duration, 15);
    expect(
      _cut(session, 'two').layers.single.frames.map((frame) => frame.id.value),
      containsAll(['one-0', 'two-0', 'two-1']),
      reason: 'the panel\'s cel went with it',
    );
    final band = session.trackFrameRangeSelection.value;
    expect(
      (band?.startFrame, band?.endFrameExclusive),
      (10, 15),
      reason: 'the band stands over the panel where it landed',
    );
  });

  // ↩️The panel went with its handwriting's id, and the writing stayed kept
  // under the cut it had left: the conte showed it blank, and the next save
  // let the writing go (2027-01-02, 1.0.1 too).
  testWidgets('🎯what is written on it goes with it, and back with the undo', (
    tester,
  ) async {
    final (session, gesture) = await carryFirst(tester, 11, written: 'words');
    final store = session.renderCaches.conteInkRowStore;
    final words = aCelFilled(
      const CanvasSize(width: 8, height: 8),
      [32, 48, 64, 255],
    );
    store.storeBakedSurface(conteInkRowKey(const CutId('one'), 'words'), words);
    Object? writtenIn(String cut) =>
        store.bakedSurfaceOrNull(conteInkRowKey(CutId(cut), 'words'));

    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      _cut(session, 'two').layers.single.timeline[0]?.memo?.inkId,
      'words',
      reason: '⛔전제',
    );
    expect(writtenIn('two'), same(words));
    expect(writtenIn('one'), isNull);
    session.undo();
    expect(writtenIn('one'), same(words));
    expect(writtenIn('two'), isNull);
    session.redo();
    expect(writtenIn('two'), same(words));
  });

  // ↩️A duplicated cut writes under the ids of the cut it was made of, and
  // the panel came to one that writes under its own: two blocks had one
  // writing, and the other was gone (2027-01-02).
  testWidgets('🎯into a cut a panel of which writes under the same id, the '
      'two go on apart — and back with the undo', (tester) async {
    const cuts = ['one', 'two'];
    final (session, gesture) = await carryFirst(
      tester,
      11,
      written: 'words',
      cuts: cuts,
    );
    final store = session.renderCaches.conteInkRowStore;
    final writings = {
      for (final (at, cut) in cuts.indexed)
        cut: aCelFilled(
          const CanvasSize(width: 8, height: 8),
          [32 + at, 48, 64, 255],
        ),
    };
    for (final MapEntry(key: cut, value: words) in writings.entries) {
      store.storeBakedSurface(conteInkRowKey(CutId(cut), 'words'), words);
    }

    /// What the panels of [cut] that are written on show, by their cels.
    Map<String, Object?> written(String cut) => {
      for (final block in _cut(session, cut).layers.single.timeline.values)
        if (block.memo?.inkId case final ink? when ink.isNotEmpty)
          block.frameId!.spelling: store.bakedSurfaceOrNull(
            conteInkRowKey(CutId(cut), ink),
          ),
    };
    void expectParted() {
      expect(written('two'), {
        'one-0': same(writings['one']),
        'two-0': same(writings['two']),
      });
      expect(written('one'), isEmpty);
    }

    await gesture.up();
    await tester.pumpAndSettle();

    expectParted();
    session.undo();
    expect(written('one'), {'one-0': same(writings['one'])});
    expect(written('two'), {'two-0': same(writings['two'])});
    session.redo();
    expectParted();
  });

  testWidgets('carried only onto the seat at cut 1\'s end it stays in cut 1',
      (tester) async {
    final (session, gesture) = await carryFirst(tester, 10);
    await gesture.up();
    await tester.pumpAndSettle();

    expect(_panels(session, 'one'), [(0, 'one-1'), (5, 'one-2'), (10, 'one-0')]);
    expect(_cut(session, 'one').duration, 15);
    expect(_cut(session, 'two').duration, 10);
  });

  // 🗣️I-73-camera-row-Q4 (유저 2026-10-09): 「밖엔 애초에 존재못하게」 — a
  // cut that gives frames keeps one for each of its camera's keys, as a
  // trim stops there.
  final answers = {
    10: 'it goes, a frame left to each key',
    11: 'it is no move: the cuts keep their lengths',
  };
  for (final MapEntry(key: keys, value: answer) in answers.entries) {
    final goes = keys == 10;
    testWidgets('🚨carried past cut 1\'s end with cut 1\'s camera keyed on '
        '$keys frames, $answer', (tester) async {
      final (session, gesture) = await carryFirst(
        tester,
        11,
        oneKeys: [for (var frame = 0; frame < keys; frame += 1) frame],
      );
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        (_cut(session, 'one').duration, _cut(session, 'two').duration),
        goes ? (10, 15) : (15, 10),
      );
      expect(
        _panels(session, 'two').first,
        goes ? (0, 'one-0') : (0, 'two-0'),
        reason: 'the panel joins cut 2 where the cuts\' lengths follow',
      );
      expect(
        _cut(session, 'one').camera.keyframes.keys,
        [for (var frame = 0; frame < keys; frame += 1) frame],
        reason: 'no key is put out',
      );
    });
  }

  testWidgets('one undo puts both cuts back', (tester) async {
    final (session, gesture) = await carryFirst(tester, 11);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_cut(session, 'one').duration, 10, reason: '⛔전제: it moved');

    session.undo();
    await tester.pumpAndSettle();

    expect(_panels(session, 'one'), [(0, 'one-0'), (5, 'one-1'), (10, 'one-2')]);
    expect(_cut(session, 'one').duration, 15);
    expect(_panels(session, 'two'), [(0, 'two-0'), (5, 'two-1')]);
    expect(_cut(session, 'two').duration, 10);
  });
}
