import 'dart:collection' show ListBase, SplayTreeMap;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte_group.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_run_behavior.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart'
    show cameraRowBornName;
import 'package:anicel/src/services/editing/default_layer_helpers.dart'
    show conteRowBornName, createCoveringLayer;
import 'package:anicel/src/ui/storyboard_layer_policy.dart';
import 'package:anicel/src/ui/storyboard_panel.dart'
    show StoryboardNoContePainter;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/model_vocabulary.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_window.dart';
import '../../helpers/dots_at.dart';

/// 🗣️I-73 (유저 2026-10-08): 「v행 아래에 콘티행 만들어서 거기서」 · 「콘티행도
/// 동일하게 하고싶으니까」 — the storyboard draws the cuts' conte layers as
/// ONE row on the track's axis, with the timeline's own row painter. This is
/// the row that painter is handed ([trackConteRowShown]), the two readings
/// it draws by, and the way a frame of the track finds the frame of a cut's
/// conte layer it stands on.
void main() {
  const trackId = TrackId('t');
  const conteMark = LayerMark(process: LayerProcess.conte);

  TimelineExposure block(String id, int length, {List<int> dots = const []}) =>
      TimelineExposure.drawing(
        FrameId(id),
        length: length,
        breakdownMarks: dotsAt(dots),
      );

  Layer conte(
    String cutId,
    Map<int, TimelineExposure> timeline, {
    String name = 'Conte',
    LayerMark mark = LayerMark.none,
    Map<String, String> names = const {},
  }) => Layer(
    id: LayerId('sb-$cutId'),
    name: name,
    kind: LayerKind.storyboard,
    mark: mark,
    frames: [
      for (final id in {
        for (final entry in timeline.values) entry.frameId!,
      })
        Frame(id: id, duration: 1, name: names[id.spelling]),
    ],
    timeline: timeline,
  );

  Cut cut(String id, int duration, {Layer? conteLayer, int gap = 0}) => Cut(
    id: CutId(id),
    name: id,
    duration: duration,
    leadingGapFrames: gap,
    canvasSize: const CanvasSize(width: 8, height: 8),
    layers: [
      Layer(id: LayerId('cel-$id'), name: 'A', frames: const []),
      ?conteLayer,
    ],
  );

  List<StoryboardTimelineLayoutEntry> entriesOf(List<Cut> cuts) =>
      buildStoryboardTimelineLayout(
        Project(
          id: const ProjectId('p'),
          name: 'P',
          createdAt: DateTime.utc(2026, 10, 8),
          tracks: [Track(id: trackId, name: 'T', cuts: cuts)],
        ),
      );

  Map<int, (String, int)> blocksOf(Layer row) => {
    for (final entry in row.timeline.entries)
      entry.key: (entry.value.frameId!.spelling, entry.value.length!),
  };

  group('the row as it is drawn', () {
    test('each cut\'s panels stand at the cut\'s own place on the track', () {
      final entries = entriesOf([
        cut(
          'a',
          10,
          conteLayer: conte('a', {0: block('a1', 4), 4: block('a2', 6)}),
        ),
        // Three frames of gap, then cut b at 13.
        cut('b', 8, gap: 3, conteLayer: conte('b', {0: block('b1', 8)})),
      ]);
      expect(entries.last.startFrame, 13, reason: '⛔전제');

      final row = trackConteRowShown(trackId, entries);

      expect(blocksOf(row), {0: ('a1', 4), 4: ('a2', 6), 13: ('b1', 8)});
      expect(row.id, trackConteRowId(trackId));
      expect(row.kind, LayerKind.storyboard);
    });

    // 🔬a-storyboard-drag-asks-every-cut-at-every-step (2026-12-28).
    test('🚨asked again of one list of cuts, the row is handed back without '
        'the list being read — each seat and each track its own', () {
      final counted = _CountedList(
        entriesOf([
          cut('a', 10, conteLayer: conte('a', {0: block('a1', 10)})),
          cut('b', 8, conteLayer: conte('b', {0: block('b1', 8)})),
        ]),
      );
      final row = trackConteRowShown(trackId, counted);
      expect(counted.reads, greaterThan(0), reason: '⛔CONTROL: counted');

      counted.reads = 0;
      expect(trackConteRowShown(trackId, counted), same(row));
      expect(counted.reads, 0);

      final rider = trackConteRowShown(trackId, counted, seat: 1);
      expect(rider.id, trackConteRowId(trackId, seat: 1));
      expect(
        trackConteRowShown(const TrackId('u'), counted).id,
        trackConteRowId(const TrackId('u')),
      );
    });

    // 🔬a-cut-hand-still-walks-every-cut-of-a-long-film (검증/서피스,
    // 2026-12-24): a film's row laid anew read the cells of every cut again.
    test('🚨laid anew for one cut, the row has that cut\'s cells read and no '
        'other\'s — each at the place it stands', () {
      final reads = <String>[];
      final cuts = [
        for (final id in ['a', 'b', 'c'])
          cut(
            id,
            10,
            conteLayer: _ReadLayer(conte(id, {0: block('${id}1', 10)}), reads),
          ),
      ];
      trackConteRowShown(trackId, entriesOf(cuts));
      expect(reads, containsAll(['a', 'b', 'c']), reason: '⛔CONTROL');
      reads.clear();

      final row = trackConteRowShown(
        trackId,
        entriesOf([cuts.first, cuts[1].copyWith(leadingGapFrames: 5), cuts.last]),
      );

      expect(blocksOf(row), {0: ('a1', 10), 15: ('b1', 10), 25: ('c1', 10)});
      expect(reads.toSet(), {'b'}, reason: 'a and c are the cuts they were');
    });

    test('🚨laid alike, it is the same row — what draws it knows it by '
        'identity (I-57)', () {
      final a = cut('a', 10, conteLayer: conte('a', {0: block('a1', 10)}));
      final [laid] = entriesOf([a]);
      // The very cut laid again — as a drag in flight lays the cuts behind
      // the one it re-times: the same instance, elsewhere.
      StoryboardTimelineLayoutEntry relaid({int by = 0, int? duration}) =>
          StoryboardTimelineLayoutEntry(
            trackId: laid.trackId,
            cutId: laid.cutId,
            trackIndex: laid.trackIndex,
            cutIndex: laid.cutIndex,
            startFrame: laid.startFrame + by,
            endFrame: laid.startFrame + by + (duration ?? laid.duration),
            duration: duration ?? laid.duration,
            cut: a,
          );
      final row = trackConteRowShown(trackId, [laid]);

      expect(
        trackConteRowShown(trackId, entriesOf([a])),
        same(row),
        reason: '↩️a new row each build: the storyboard repainted the whole '
            'film\'s conte cells, and said them all again, for a cut '
            'crossed under the playhead',
      );
      // Each laying is asked right after [laid]'s row was, so it is told
      // apart from THAT one.
      for (final (other, seat, reason) in [
        ([relaid(by: 3)], 0, 'the very cut moved is another row'),
        ([relaid(duration: 6)], 0, 'and so is the very cut held shorter'),
        (entriesOf([cut('z', 4), a]), 0, 'and the cut laid after another'),
        (entriesOf([a, cut('z', 4)]), 0, 'and the cut with another after'),
        (
          entriesOf([
            cut('a', 10, conteLayer: conte('a', {0: block('a2', 10)})),
          ]),
          0,
          'and another cut in its place',
        ),
        ([laid], 1, 'and the row at another seat'),
      ]) {
        final kept = trackConteRowShown(trackId, [laid]);
        expect(
          trackConteRowShown(trackId, other, seat: seat),
          isNot(same(kept)),
          reason: reason,
        );
      }
    });

    test('🚨a cut edited where no row of its conte group reads it lays '
        'the same row — a lane twirled on a cel makes a new cut, and the '
        'conte row reads none of it (11-22)', () {
      final a = cut('a', 10, conteLayer: conte('a', {0: block('a1', 10)}));
      final row = trackConteRowShown(trackId, entriesOf([a]));
      final twirled = a.copyWith(
        layers: [
          for (final layer in a.layers)
            if (layer.kind == LayerKind.storyboard)
              layer
            else
              layer.copyWith(lanesExpanded: !layer.lanesExpanded),
        ],
      );
      expect(twirled, isNot(same(a)), reason: '⛔premise: a new cut');

      expect(
        trackConteRowShown(trackId, entriesOf([twirled])),
        same(row),
        reason: '↩️kept for the very cut: the whole film\'s conte row was '
            'laid and painted again for a twirl on the camera row',
      );
    });

    test('🚨an attach row of the conte edited lays its seat\'s row again — '
        'the row is kept by every row of the cut\'s conte group, the ones '
        'it is laid from', () {
      final base = conte('a', {0: block('a1', 10)});
      final cel = Layer(id: const LayerId('cel-a'), name: 'A', frames: const []);
      Cut withRider(int length) => Cut(
        id: const CutId('a'),
        name: 'a',
        duration: 10,
        canvasSize: const CanvasSize(width: 8, height: 8),
        layers: [
          cel,
          base,
          Layer(
            id: const LayerId('over-a'),
            name: 'over',
            kind: LayerKind.storyboard,
            attachedToLayerId: base.id,
            attachedPlacement: AttachedPlacement.above,
            attachedMode: AttachedMode.free,
            frames: [
              Frame(id: const FrameId('o1'), duration: 1),
            ],
            timeline: {0: block('o1', length)},
          ),
        ],
      );
      final row = trackConteRowShown(
        trackId,
        entriesOf([withRider(4)]),
        seat: 1,
      );
      expect(blocksOf(row), {0: ('o1', 4)}, reason: '⛔premise: seat +1');

      final again = trackConteRowShown(
        trackId,
        entriesOf([withRider(7)]),
        seat: 1,
      );

      expect(again, isNot(same(row)));
      expect(blocksOf(again), {0: ('o1', 7)});
    });

    test('each row of one conte lays its own blocks, and the same cut laid '
        'to another length its blocks to that', () {
      final held = cut('a', 10, conteLayer: conte('a', {0: block('a1', 10)}));
      final a = held.copyWith(
        layers: [
          ...held.layers,
          Layer(
            id: const LayerId('over'),
            name: 'Over',
            kind: LayerKind.animation,
            attachedToLayerId: const LayerId('sb-a'),
            attachedPlacement: AttachedPlacement.above,
            attachedMode: AttachedMode.free,
            frames: [Frame(id: const FrameId('o1'), duration: 1)],
            timeline: {0: block('o1', 10)},
          ),
        ],
      );
      final [laid] = entriesOf([a]);
      // A drag in flight: the cut is what it was, its length on the track not.
      final shorter = StoryboardTimelineLayoutEntry(
        trackId: laid.trackId,
        cutId: laid.cutId,
        trackIndex: laid.trackIndex,
        cutIndex: laid.cutIndex,
        startFrame: 0,
        endFrame: 6,
        duration: 6,
        cut: a,
      );

      for (final (entry, length) in [(laid, 10), (shorter, 6), (laid, 10)]) {
        expect(
          [
            for (final seat in [0, 1])
              blocksOf(trackConteRowShown(trackId, [entry], seat: seat)),
          ],
          [
            {0: ('a1', length)},
            {0: ('o1', length)},
          ],
          reason: 'laid $length frames long',
        );
      }
    });

    test('a cut with no conte layer, and a gap, hold nothing', () {
      final entries = entriesOf([
        cut('a', 10),
        cut('b', 8, gap: 3, conteLayer: conte('b', {0: block('b1', 8)})),
      ]);

      expect(blocksOf(trackConteRowShown(trackId, entries)), {
        13: ('b1', 8),
      });
      expect(
        trackConteRowShown(trackId, entriesOf([cut('a', 10)])).timeline,
        isEmpty,
      );
    });

    test('the blocks are the row\'s as the coverage rule reads them: the '
        'last runs to the cut\'s end, whatever its stored length says', () {
      final entries = entriesOf([
        cut(
          'a',
          12,
          conteLayer: conte('a', {0: block('a1', 4), 4: block('a2', 3)}),
        ),
      ]);

      expect(blocksOf(trackConteRowShown(trackId, entries)), {
        0: ('a1', 4),
        4: ('a2', 8),
      });
    });

    // F-227: a cut an O.L arrives into keeps its conte after the のりしろ it
    // owes — its first panel held back over it, as a ghost before the row's
    // first real block, and the leaving cut's last panel held on past its
    // end. The row shows the CONTE: neither margin, and each panel where
    // the conte puts it.
    test('🚨a cut an O.L arrives into shows its panels from its own start, '
        'not from the のりしろ before its conte', () {
      const head = TimelineRunEdgeGhost(
        side: TimelineRunEdgeSide.start,
        mode: TimelineRunEdgeMode.hold,
      );
      const tail = TimelineRunEdgeGhost(
        side: TimelineRunEdgeSide.end,
        mode: TimelineRunEdgeMode.hold,
      );
      final entries = entriesOf([
        cut(
          'a',
          24,
          conteLayer: conte('a', {
            0: block('a1', 12),
            12: block('a2', 12),
            24: const TimelineExposure.drawing(
              FrameId('a2'),
              length: 6,
              ghostOf: tail,
            ),
          }),
        ),
        cut(
          'b',
          24,
          conteLayer: conte('b', {
            0: const TimelineExposure.drawing(
              FrameId('b1'),
              length: 6,
              ghostOf: head,
            ),
            6: block('b1', 12),
            18: block('b2', 12),
          }),
        ),
      ]);

      final row = trackConteRowShown(trackId, entries);

      expect(blocksOf(row), {
        0: ('a1', 12),
        12: ('a2', 12),
        24: ('b1', 12),
        36: ('b2', 12),
      });
      expect(
        row.timeline.values.any((entry) => entry.ghost),
        isFalse,
        reason: 'a margin is not a panel',
      );
    });

    test('a block keeps what it carries — its in-between dots and its '
        'memo', () {
      final entries = entriesOf([
        cut(
          'a',
          10,
          conteLayer: conte('a', {
            0: TimelineExposure.drawing(
              const FrameId('a1'),
              length: 10,
              breakdownMarks: {3: InbetweenMark.two},
              memo: const ExposureMemo.empty().copyWith(actionMemo: 'runs'),
            ),
          }),
        ),
      ]);

      final shown = trackConteRowShown(trackId, entries).timeline[0]!;

      expect(shown.breakdownOffsets, [3]);
      expect(shown.memo?.actionMemo, 'runs');
    });

    test('it wears the FIRST conte layer\'s name and colour label — and, '
        'while no cut has one, the kind\'s own word and no label', () {
      final entries = entriesOf([
        cut('a', 4),
        cut(
          'b',
          4,
          conteLayer: conte(
            'b',
            {0: block('b1', 4)},
            name: 'B',
            mark: conteMark,
          ),
        ),
        cut('c', 4, conteLayer: conte('c', {0: block('c1', 4)}, name: 'C')),
      ]);

      final row = trackConteRowShown(trackId, entries);
      expect((row.name, row.mark), ('B', conteMark));
      expect(
        conteHeadRowAt([for (final entry in entries) entry.cut], 0)?.id,
        const LayerId('sb-b'),
      );

      expect(trackConteRowName([for (final entry in entries) entry.cut]), 'B');

      final bare = entriesOf([cut('a', 4)]);
      final bareCuts = [for (final entry in bare) entry.cut];
      expect(trackConteRowShown(trackId, bare).mark, LayerMark.none);
      expect(conteHeadRowAt(bareCuts, 0), isNull);
      // One name wherever the row is written: the rail's label reads
      // [trackConteRowName], the flip window the row as drawn — the name a
      // conte row is born with, in every program language. 🗣️F-322 (유저
      // 2026-10-09): 「처음 이름이 한글로 콘티이고 칸 생성 하고나면 Conte로
      // 바뀌는데 그냥 통일. 멋대로 한글로 콘티라고 하지말것」.
      final before = AppText.settings.value;
      addTearDown(() => AppText.settings.value = before);
      AppText.settings.value = const AppLanguageSettings(
        programLanguage: AppLanguage.ko,
      );
      expect(
        LayerKind.storyboard.labelFor(AppText.language),
        isNot(conteRowBornName),
        reason: '⛔전제: the kind\'s Korean word is not the row\'s name',
      );
      expect(trackConteRowName(bareCuts), conteRowBornName);
      expect(trackConteRowShown(trackId, bare).name, conteRowBornName);
      expect(
        createCoveringLayer(
          layerId: const LayerId('born'),
          frameId: const FrameId('born-1'),
          cut: bareCuts.single,
        ).name,
        conteRowBornName,
        reason: 'the row the first panel makes is called the same',
      );
    });

    test('a camera row in a gap is called what the track\'s cameras are, '
        'not the kind\'s word — and what one is born as with none', () {
      final before = AppText.settings.value;
      addTearDown(() => AppText.settings.value = before);
      AppText.settings.value = const AppLanguageSettings(
        programLanguage: AppLanguage.ko,
      );
      Cut withCamera(String id, String name) => cut(id, 4).copyWith(
        layers: [
          Layer(
            id: LayerId('$id-cam'),
            name: name,
            kind: LayerKind.camera,
            frames: const [],
          ),
        ],
      );

      final cuts = [withCamera('a', 'CAM'), withCamera('b', 'CAM')];
      expect(trackCameraRowName(cuts, standingIn: null), 'CAM');
      expect(
        trackCameraRowName([cut('a', 4)], standingIn: null),
        cameraRowBornName,
      );
    });
  });

  group('a frame of the track and the frame of the cut\'s conte layer it '
      'stands on', () {
    final plain = conte('b', {0: block('b1', 12), 12: block('b2', 12)});
    // The O.L's のりしろ: six frames before the conte.
    final arriving = conte('b', {
      0: const TimelineExposure.drawing(
        FrameId('b1'),
        length: 6,
        ghostOf: TimelineRunEdgeGhost(
          side: TimelineRunEdgeSide.start,
          mode: TimelineRunEdgeMode.hold,
        ),
      ),
      6: block('b1', 12),
      18: block('b2', 12),
    });
    StoryboardTimelineLayoutEntry entryOf(Layer row) => entriesOf([
      cut('a', 24),
      cut('b', 24, conteLayer: row),
    ]).last;

    test('a cut that begins its conte at 0: the frame counted from the '
        'cut\'s start', () {
      final entry = entryOf(plain);
      expect(conteRowOwnFrameAt(entry, 24), 0);
      expect(conteRowOwnFrameAt(entry, 30), 6);
      expect(conteRowGlobalFrameOf(entry, 6), 30);
    });

    test('🚨a cut an O.L arrives into: that much further into the row — '
        'past the のりしろ', () {
      final entry = entryOf(arriving);
      expect(conteRowOwnFrameAt(entry, 24), 6);
      expect(conteRowOwnFrameAt(entry, 30), 12);
      expect(conteRowGlobalFrameOf(entry, 6), 24);
      expect(conteRowGlobalFrameOf(entry, 18), 36);
    });

    test('a frame outside the cut is held to the cut — a drag that leaves '
        'its cut stops at its edge', () {
      final entry = entryOf(arriving);
      expect(conteRowOwnFrameAt(entry, 3), 6, reason: 'before it');
      expect(conteRowOwnFrameAt(entry, 99), 29, reason: 'past it');
      expect(conteRowOwnFrameAt(entryOf(plain), 99), 23);
    });
  });

  group('what a cell of a row\'s own blocks shows, read off the row alone', () {
    final row = Layer(
      id: const LayerId('row'),
      name: 'R',
      kind: LayerKind.storyboard,
      frames: [
        Frame(
          id: const FrameId('named'),
          duration: 1,
          name: 'LO',
        ),
        Frame(id: const FrameId('bare'), duration: 1),
      ],
      timeline: {
        2: block('named', 4, dots: const [2]),
        8: block('bare', 1),
      },
    );

    test('a block\'s first cell, the cells it holds, its dot, and nothing', () {
      expect(
        [
          for (var frame = -1; frame <= 9; frame += 1)
            timelineOwnCelsStateAt(row, frame),
        ],
        [
          TimelineCellExposureState.uncovered, // -1
          TimelineCellExposureState.uncovered, // 0
          TimelineCellExposureState.uncovered, // 1
          TimelineCellExposureState.drawingStart, // 2
          TimelineCellExposureState.held, // 3
          TimelineCellExposureState.markTwoHeld, // 4: offset 2
          TimelineCellExposureState.held, // 5
          TimelineCellExposureState.uncovered, // 6
          TimelineCellExposureState.uncovered, // 7
          TimelineCellExposureState.drawingStart, // 8
          TimelineCellExposureState.uncovered, // 9
        ],
      );
    });

    test('the name of the cel the block covering a cell shows', () {
      expect(timelineOwnCelAt(row, 2)?.name, 'LO');
      expect(
        timelineOwnCelAt(row, 5)?.name,
        'LO',
        reason: 'held: the same cel',
      );
      expect(
        timelineOwnCelAt(row, 6)?.name,
        isNull,
        reason: 'nothing covers it',
      );
      expect(timelineOwnCelAt(row, 8)?.name, isNull, reason: 'an unnamed cel');
      expect(timelineOwnCelAt(row, -1)?.name, isNull);
    });
  });

  test('the row\'s address names its track, and no other id names one', () {
    expect(trackIdOfConteRow(trackConteRowId(trackId)), trackId);
    expect(trackIdOfConteRow(const LayerId('sb-a')), isNull);
    expect(trackIdOfConteRow(const LayerId('v-track:t')), isNull);
  });

  test('a create button is laid only inside the window — a cut with no '
      'conte layer far off the screen costs no plate', () {
    // Two cuts with no conte layer, 50 000 frames apart on a 10px cell.
    const cell = 10.0;
    const far = 50000;
    TimelineFrameGeometry over(double viewport) => TimelineFrameGeometry(
      frameCellExtent: cell,
      frameStartIndex: 0,
      frameEndIndexExclusive: 100000,
      viewExtentPx: viewport,
    );
    final geometry = TimelineFrameGeometryHandle(over(400));
    addTearDown(geometry.dispose);
    final bucket = ValueNotifier<int>(0);
    addTearDown(bucket.dispose);
    List<RRect> plates({double viewport = 400}) {
      geometry.value = over(viewport);
      return StoryboardNoContePainter(
        spans: const [
          (start: 0, endExclusive: 10),
          (start: far, endExclusive: far + 10),
        ],
        geometry: geometry,
        crossAxisExtent: 30,
        baseTextStyle: const TextStyle(),
        windowBucket: bucket,
      ).plates();
    }

    expect(
      [for (final plate in plates()) plate.left],
      [0],
      reason: 'at the head of the track, the far cut is past the window',
    );

    bucket.value = far ~/ timelineFrameWindowSpanFor(cell);
    expect(
      [for (final plate in plates()) plate.left],
      [geometry.value.edgeAt(far)],
      reason: 'and out there, the first cut is before it',
    );

    expect(
      plates(viewport: 0),
      hasLength(2),
      reason: 'CONTROL: with no viewport to window by, both are laid',
    );
  });

}

/// [of] as a row that notes each time its blocks are read, by its cut.
class _ReadLayer extends Layer {
  _ReadLayer(Layer of, this._reads)
    : super(
        id: of.id,
        name: of.name,
        kind: of.kind,
        frames: of.frames,
        timeline: of.timeline,
      );

  final List<String> _reads;

  @override
  SplayTreeMap<int, TimelineExposure> get timeline {
    _reads.add(id.value.split('-').last);
    return super.timeline;
  }
}

/// A list of cuts that counts each entry read of it.
class _CountedList extends ListBase<StoryboardTimelineLayoutEntry> {
  _CountedList(this._of);

  final List<StoryboardTimelineLayoutEntry> _of;
  int reads = 0;

  @override
  int get length => _of.length;

  @override
  set length(int value) => throw UnsupportedError('fixed');

  @override
  StoryboardTimelineLayoutEntry operator [](int index) {
    reads += 1;
    return _of[index];
  }

  @override
  void operator []=(int index, StoryboardTimelineLayoutEntry value) =>
      throw UnsupportedError('fixed');
}
