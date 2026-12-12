import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_section_defaults.dart'
    show createTrackTransitionLayer;
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectGroupLaneId, effectLaneId;
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineBlockCornerRadiusAt, timelineStandingWashColor;
import 'package:anicel/src/ui/timeline/timeline_frame_coordinate_policy.dart'
    show timelineFrameEdge;

import '../storyboard_cut_block_probe.dart';
import '../../helpers/repaint_strays.dart';
import '../../helpers/storyboard_host.dart';
import '../../helpers/named_finders.dart';

/// 🗣️F-248 (유저 2026-09-30 「외곽라인말고 블럭을 바탕색으로서 강조색 표시.
/// 전처럼 연하게」, 10-01 「재생헤드가 선 블록」), on the conte: the unit you
/// stand on wears the standing wash — an S row's sound, the one cell beside
/// it, a lane's cell — and the V row's cut wears it on its bands instead
/// (`storyboard_cut_block_bands_test`), never over its pictures. One
/// standing place: on an S row, the S row's block alone (유저 10-01 「s행에서면
/// s행블록만 칠해지도록」).
///
/// 🗣️F-268 (유저 2026-10-03): 「블록에선 블록이 꼭짓점 둥그니까 괜찮은데 빈칸은
/// 각진 사각형이기때문에 그에맞춰 사각형으로 칠하도록」 — and it wears the SHAPE
/// of what it stands on: a sound's or a span's corner, a cell's square.
///
/// The timeline's half is `the_block_you_stand_on_wears_the_wash_test`.
void main() {
  const trackEffect = EffectId('sb-fx');

  Project project() => Project(
    id: const ProjectId('conte-wash'),
    name: 'Conte wash',
    createdAt: DateTime.utc(2026, 10, 1),
    tracks: [
      Track(
        id: const TrackId('sb-track'),
        name: 'Video',
        cuts: [
          Cut(
            id: const CutId('cut-1'),
            name: 'cut-1',
            duration: 8,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              Layer(
                id: const LayerId('cel'),
                name: 'A',
                frames: const [],
                timeline: const {},
              ),
              // Two panels: [0, 3) and [3, 8).
              Layer(
                id: const LayerId('sb'),
                name: 'SB',
                kind: LayerKind.storyboard,
                frames: [
                  for (final id in ['p-1', 'p-2'])
                    Frame(id: FrameId(id), duration: 1),
                ],
                timeline: const {
                  0: TimelineExposure.drawing(FrameId('p-1'), length: 3),
                  3: TimelineExposure.drawing(FrameId('p-2'), length: 5),
                },
              ),
            ],
          ),
        ],
        // A span over [5, 7).
        transitionLayer: createTrackTransitionLayer(
          const TrackId('sb-track'),
        ).copyWith(
          instructions: {
            5: const InstructionEvent(instructionId: 'ol', length: 2),
          },
        ),
        effects: [
          LayerEffect(
            id: trackEffect,
            kind: EffectKind.brightnessContrast,
            parameters: {'brightness': EffectParameter(value: 0.4)},
          ),
        ],
        seLayers: [
          Layer(
            id: const LayerId('se-row-1'),
            name: 'S1',
            kind: LayerKind.se,
            frames: [
              Frame(
                id: const FrameId('f-one'),
                duration: 3,
                name: 'One!',
              ),
            ],
            // A sound over [1, 4).
            timeline: const {
              1: TimelineExposure.drawing(FrameId('f-one'), length: 3),
            },
          ),
        ],
      ),
    ],
  );

  /// The conte as its tab hosts it ([pumpStoryboardHost]).
  Future<EditorSessionManager> openConte(WidgetTester tester) =>
      pumpStoryboardHost(tester, project(), surface: const Size(1400, 900));

  Future<EditorSessionManager> standOnTheSRow(WidgetTester tester) async {
    final session = await openConte(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(
          const ValueKey<String>('storyboard-se-label-sb-track-1'),
        ),
        matching: find.text('S1'),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  final wash = find.byKey(const ValueKey<String>('storyboard-standing-wash'));
  Rect playhead(WidgetTester tester) =>
      tester.getRect(find.byKey(const ValueKey<String>('storyboard-playhead')));

  /// The conte's zoom. ↩️Read off the playhead's width, which is a cell the
  /// frame axis lays (F-220): the zoom itself while the conte opened on a
  /// whole pixel, 7 or 8 at the 7.68 it opens at since F-403.
  double zoom(WidgetTester tester) => tester
      .widget<StoryboardPanel>(find.byType(StoryboardPanel))
      .pixelsPerFrame;

  /// The frames the wash covers, read against the playhead's cell at
  /// [frame], and the row it lies on.
  ({int start, int end, Rect row}) washed(WidgetTester tester, int frame) {
    final cell = zoom(tester);
    final origin = playhead(tester).left - timelineFrameEdge(frame, cell);
    final rect = tester.getRect(wash);
    return (
      start: ((rect.left - origin) / cell).round(),
      end: ((rect.right - origin) / cell).round(),
      row: Rect.fromLTRB(0, rect.top, 0, rect.bottom),
    );
  }

  /// The corner the wash wears, and the one a BLOCK of its own cells wears
  /// — sized by the zoom, as the blocks are.
  BorderRadiusGeometry? corner(WidgetTester tester) =>
      (tester.widget<DecoratedBox>(wash).decoration as BoxDecoration)
          .borderRadius;
  BorderRadius blockCorner(WidgetTester tester) => BorderRadius.all(
    timelineBlockCornerRadiusAt(
      cellExtent: zoom(tester),
      crossExtent: tester.getRect(wash).height,
    ),
  );

  Rect rowOf(WidgetTester tester, String key) {
    final row = tester.getRect(find.byKey(ValueKey<String>(key)));
    return Rect.fromLTRB(0, row.top, 0, row.bottom);
  }

  testWidgets('on an S row, its sound — and beside it, the one cell', (
    tester,
  ) async {
    final session = await standOnTheSRow(tester);
    session.selectGlobalFrame(2);
    await tester.pumpAndSettle();
    expect(washed(tester, 2), (
      start: 1,
      end: 4,
      row: rowOf(tester, 'storyboard-se-row-0-1'),
    ));
    expect(
      standingCutWash(tester),
      isNull,
      reason: 'one standing place — the V row\'s cut wears none',
    );
    expect(corner(tester), blockCorner(tester), reason: 'a sound is round');
    expect(blockCorner(tester), isNot(BorderRadius.zero), reason: '⛔전제');

    session.selectGlobalFrame(5);
    await tester.pumpAndSettle();
    expect(washed(tester, 5).start, 5);
    expect(washed(tester, 5).end, 6);
    expect(corner(tester), BorderRadius.zero, reason: 'F-268: 빈칸은 각지게');
  });

  testWidgets('a stand on another row takes the wash off the V row\'s cut '
      'and paints none of the V row', (tester) async {
    final session = await openConte(tester);
    expect(standingCutWash(tester), isNotNull, reason: '⛔전제: on the V row');
    session.standing.selectRow(const LayerRowAddress(LayerId('se-row-1')));
    await tester.pump(null, EnginePhase.layout);
    expect(
      repaintStrays(
        tester.renderObject(
          find.byKey(
            const ValueKey<String>('storyboard-track-timeline-area-sb-track'),
          ),
        ),
        allowed: const {},
      ),
      isEmpty,
      reason: 'F-657-Q2: the wash lies over the row — ↩️its bands wore it',
    );
    await tester.pump();
    expect(standingCutWash(tester), isNull);
  });

  testWidgets('on the transition row, its span', (tester) async {
    final session = await openConte(tester);
    session.standing.selectRow(
      LayerRowAddress(session.activeTrack.transitionLayer.id),
    );
    session.selectGlobalFrame(6);
    await tester.pumpAndSettle();
    expect(washed(tester, 6), (
      start: 5,
      end: 7,
      row: rowOf(tester, 'storyboard-transition-row-sb-track'),
    ));
    expect(corner(tester), blockCorner(tester));

    session.selectGlobalFrame(2);
    await tester.pumpAndSettle();
    expect(washed(tester, 2).end - washed(tester, 2).start, 1);
    expect(corner(tester), BorderRadius.zero, reason: 'F-268: beside it');
  });

  testWidgets('on the V row, nothing over its pictures — the cut under the '
      'playhead wears it on its band ground', (tester) async {
    await openConte(tester);
    expect(
      find.byKey(const ValueKey<String>('storyboard-standing-cell')),
      findsOneWidget,
      reason: 'premise: the rail rests on the V row and stands there',
    );
    final cut = cutBlocksPainter(tester).blocks().single.cutId.value;
    final stood = standingCutWash(tester);
    expect(stood, isNotNull);
    expect(washLiesOverCut(tester, stood!.rect, cut), isTrue);
    final block = cutBlockScreenRect(tester, cut);
    expect(
      stood.wash.ground.any(
        (rect) => rect.contains(block.center - stood.rect.topLeft),
      ),
      isFalse,
      reason: '「썸네일 제외한 띠 부분」',
    );
    // Painted so: in the cut's corners, over its band ground and not over
    // its picture.
    expect(
      find.byKey(const ValueKey<String>('storyboard-standing-wash')),
      paints
        ..clipRRect(
          rrect: RRect.fromRectAndRadius(
            Offset.zero & stood.rect.size,
            stood.wash.corner,
          ),
        )
        ..path(
          color: timelineStandingWashColor,
          includes: [stood.wash.ground.first.center],
          excludes: [block.center - stood.rect.topLeft],
        ),
    );
  });

  // 🗣️I-73 (유저 2026-10-08: 「콘티행에 서야 콘티행에 서도록」): the conte row
  // is a row of its own, and its panel is the block you stand on there.
  testWidgets('on the conte row, its panel — and the cut above it wears '
      'none', (tester) async {
    final session = await openConte(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('storyboard-conte-label-sb-track')),
    );
    await tester.pumpAndSettle();
    session.selectGlobalFrame(4);
    await tester.pumpAndSettle();

    expect(washed(tester, 4), (
      start: 3,
      end: 8,
      row: rowOf(tester, 'storyboard-conte-row-sb-track'),
    ));
    expect(corner(tester), blockCorner(tester), reason: 'a frame block');
    expect(
      standingCutWash(tester),
      isNull,
      reason: 'one standing place — the V row\'s cut wears none',
    );

    session.selectGlobalFrame(1);
    await tester.pumpAndSettle();
    expect(washed(tester, 1).start, 0);
    expect(washed(tester, 1).end, 3);
  });

  testWidgets('on a lane, its cell', (tester) async {
    await openConte(tester);
    await tester.tap(
      find.named('storyboard-track-lane-toggle-sb-track'),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.named(
        'storyboard-lane-group-toggle-v-track:sb-track-'
        '${effectGroupLaneId(trackEffect)}',
      ),
    );
    await tester.pumpAndSettle();
    final laneKey =
        'storyboard-track-lane-row-0-${effectLaneId(trackEffect, 'brightness')}';
    final lane = find.byKey(ValueKey<String>(laneKey));
    await tester.ensureVisible(lane);
    await tester.pumpAndSettle();
    final laneRect = tester.getRect(lane);
    await tester.tapAt(Offset(laneRect.left + 6, laneRect.center.dy));
    await tester.pumpAndSettle();

    expect(washed(tester, 0), (start: 0, end: 1, row: rowOf(tester, laneKey)));
    expect(corner(tester), BorderRadius.zero, reason: 'F-268: a lane\'s cell');
  });

  testWidgets('through a comma drag on the sound, the sound as it is '
      'previewed (H12)', (tester) async {
    final session = await standOnTheSRow(tester);
    session.selectGlobalFrame(2);
    await tester.pumpAndSettle();
    expect(
      session.edgeDrag.beginExposureEdgeDrag(
        layerId: const LayerId('se-row-1'),
        blockStartIndex: 1,
        edge: TimelineBlockEdge.end,
      ),
      isTrue,
      reason: 'premise: the sound is there to grab',
    );
    session.edgeDrag.updateExposureEdgeDrag(2);
    await tester.pump();
    expect(washed(tester, 2).end, 6);

    session.edgeDrag.cancelExposureEdgeDrag();
    await tester.pumpAndSettle();
  });
}
