import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/berth_row.dart';
import 'package:anicel/src/ui/timeline/layer_rail_columns.dart'
    show LayerFoldTwirl;

import '../../helpers/repaint_strays.dart';
import '../../helpers/storyboard_host.dart';
import '../storyboard_cut_block_probe.dart';

/// 🚨A CUT A SCRUB CROSSES PAINTS NO CONTE HEAD WHOSE FACE HOLDS, AND A
/// BUILD JUDGES EACH CONTE SEAT ONCE (card
/// a-cut-change-rebuilds-the-conte-seats-looking-up-every-layer).
///
/// 🔬메인PC (12-09 02시), the user's OP, a ruler drag across 43 cuts: a
/// crossing's build was 48.7 ms at the median — the rail's rows read anew
/// (the track's rows 14%, the conte seats 7%) — and its paint painted every
/// conte head again whole (its words 12%, its plate 9%), heads that showed
/// what they showed.
///
/// A conte seat's head and the camera row's stand for the layer of the cut
/// stood in — another layer at every crossing, with the same face: the
/// head is handed back, and what it shows is asked by what it shows.
const _track = TrackId('t');

/// The four seats of each cut's conte group, top first.
const _seats = ['over2', 'over', 'conte', 'under'];

Layer _row(String cut, String id, {AttachedPlacement? placement}) => Layer(
  id: LayerId('$cut-$id'),
  name: id,
  kind: LayerKind.storyboard,
  attachedToLayerId: placement == null ? null : LayerId('$cut-conte'),
  attachedPlacement: placement ?? AttachedPlacement.below,
  attachedMode: AttachedMode.free,
  frames: [Frame(id: FrameId('$cut-$id-0'), duration: 1)],
  timeline: {0: TimelineExposure.drawing(FrameId('$cut-$id-0'), length: 12)},
);

/// Six cuts of twelve frames, each with a camera and a conte group of
/// four rows alike — or of the conte and the row riding it above alone,
/// with [twoSeats]; the rows riding above it hidden with [aboveHidden].
Project _film({bool twoSeats = false, bool aboveHidden = false}) => Project(
  id: const ProjectId('p'),
  name: 'P',
  createdAt: DateTime.utc(2026, 12, 9),
  tracks: [
    Track(
      id: _track,
      name: 'V',
      cuts: [
        for (var i = 0; i < 6; i += 1)
          Cut(
            id: CutId('c$i'),
            name: '$i',
            duration: 12,
            canvasSize: const CanvasSize(width: 64, height: 36),
            camera: CutCamera(
              keyframes: {
                0: CameraPose(center: CanvasPoint(x: 32, y: 18)),
              },
            ),
            layers: [
              Layer(
                id: LayerId('c$i-cel'),
                name: 'A',
                frames: const [],
                timeline: const {},
              ),
              if (!twoSeats)
                _row('c$i', 'under', placement: AttachedPlacement.below),
              _row('c$i', 'conte'),
              for (final id in ['over', if (!twoSeats) 'over2'])
                _row(
                  'c$i',
                  id,
                  placement: AttachedPlacement.above,
                ).copyWith(isVisible: !aboveHidden),
            ],
          ),
      ],
    ),
  ],
);

String _labelKey(int seat) => switch (seat) {
  0 => 'storyboard-conte-label-t',
  > 0 => 'storyboard-conte+$seat-label-t',
  _ => 'storyboard-conte$seat-label-t',
};

void main() {
  testWidgets('🚨a cut a scrub crosses paints no conte head, nor the camera '
      'row\'s, that shows what it showed — each standing for the cut it '
      'crossed into', (tester) async {
    final session = await pumpStoryboardHost(tester, _film());
    session.frameScrub.scrubGlobalFrame(2);
    await tester.pumpAndSettle();
    final heads = {
      for (final seat in [2, 1, 0, -1]) _labelKey(seat),
      'storyboard-camera-label-t',
    };
    for (final head in heads) {
      expect(
        find.byKey(ValueKey<String>(head)),
        findsOneWidget,
        reason: '⛔premise: $head is on the rail',
      );
    }

    session.frameScrub.scrubGlobalFrame(14);
    await tester.pump(null, EnginePhase.layout);

    expect(session.activeCutId, const CutId('c1'), reason: '⛔premise');
    for (final (index, seat) in [2, 1, 0, -1].indexed) {
      final label = find.byKey(ValueKey<String>(_labelKey(seat)));
      expect(
        BerthRow.at(tester.element(label))?.id,
        LayerId('c1-${_seats[index]}'),
        reason: 'not vacuous: the head stands for the cut crossed into',
      );
    }
    for (final head in heads) {
      expect(
        repaintStrays(
          tester.renderObject(find.byKey(ValueKey<String>(head))),
          allowed: const {},
        ),
        isEmpty,
        reason: '$head shows what it showed',
      );
    }
    await tester.pump();
  });

  testWidgets('🚨a cut a scrub crosses while you stand on the V row paints '
      'none of the V row — the wash of the cut you stand on moves over it '
      '(F-657-Q2)', (tester) async {
    final session = await pumpStoryboardHost(tester, _film());
    session.standOnRow(
      const TrackRowAddress(_track),
      panel: WorkingPanel.storyboard,
    );
    session.frameScrub.scrubGlobalFrame(2);
    await tester.pumpAndSettle();
    final stood = standingCutWash(tester);
    expect(
      stood != null && washLiesOverCut(tester, stood.rect, 'c0'),
      isTrue,
      reason: '⛔premise: on the V row, in c0',
    );

    session.frameScrub.scrubGlobalFrame(14);
    await tester.pump(null, EnginePhase.layout);

    expect(session.activeCutId, const CutId('c1'), reason: '⛔premise');
    expect(
      repaintStrays(
        tester.renderObject(
          find.byKey(
            const ValueKey<String>('storyboard-track-timeline-area-t'),
          ),
        ),
        allowed: const {},
      ),
      isEmpty,
      reason: '↩️its blocks\' words and its edges painted again — 🔬1.5 ms '
          'of a crossing\'s 2.4 ms paint (검증 12-11)',
    );
    await tester.pump();
    final moved = standingCutWash(tester);
    expect(
      moved != null && washLiesOverCut(tester, moved.rect, 'c1'),
      isTrue,
      reason: 'not vacuous: the wash went with the cut',
    );
  });

  /// What one build of the panel showing [film] asks: each layer's fx
  /// state, by layer, and the track's — the cut stood in moved from c0 to
  /// c1, as a crossing builds it.
  Future<({Map<LayerId, int> layers, int track})> askedByABuild(
    WidgetTester tester,
    Project film,
  ) async {
    final layers = <LayerId, int>{};
    var track = 0;
    final activeCut = ValueNotifier(const CutId('c0'));
    addTearDown(activeCut.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<CutId>(
            valueListenable: activeCut,
            builder: (_, cut, _) => StoryboardPanel(
              project: film,
              stoodCut: ValueNotifier<CutId?>(cut),
              layerFxStateOf: (id) {
                layers.update(id, (count) => count + 1, ifAbsent: () => 1);
                return LayerFxState.on;
              },
              // The V row's filter, asked as the track's rows are laid.
              trackFxStateOf: (_) {
                track += 1;
                return LayerFxState.on;
              },
            ),
          ),
        ),
      ),
    );
    layers.clear();
    track = 0;
    activeCut.value = const CutId('c1');
    await tester.pump();
    return (layers: layers, track: track);
  }

  testWidgets('the conte head\'s fold halves say whether the rows on their '
      'side show anything, as the timeline\'s do (I-175) — handed to the '
      'head with its eye', (tester) async {
    bool? lit(AttachedPlacement side) => tester
        .widgetList<LayerFoldTwirl>(
          find.descendant(
            of: find.byKey(ValueKey<String>(_labelKey(0))),
            matching: find.byType(LayerFoldTwirl),
          ),
        )
        .where((twirl) => twirl.side == side)
        .singleOrNull
        ?.lit;

    await pumpStoryboardHost(tester, _film());
    expect(lit(AttachedPlacement.above), isTrue, reason: '⛔premise');

    await pumpStoryboardHost(tester, _film(aboveHidden: true));
    expect(lit(AttachedPlacement.above), isFalse, reason: 'none shows');
    expect(lit(AttachedPlacement.below), isTrue, reason: 'its own side');
  });

  testWidgets('a build judges each conte seat once — not once for every '
      'seat that asks the seats', (tester) async {
    final asked = await askedByABuild(tester, _film());

    // A seat speaks by its first cut's row ([conteHeadAt]).
    for (final seat in _seats) {
      expect(
        asked.layers[LayerId('c0-$seat')],
        allOf(isNotNull, lessThan(_seats.length)),
        reason: 'c0-$seat: the seats are judged once a build',
      );
    }
  });

  testWidgets('a build lays the track\'s rows once, however many seats ask '
      'them', (tester) async {
    final two = await askedByABuild(tester, _film(twoSeats: true));
    final four = await askedByABuild(tester, _film());

    expect(two.track, greaterThan(0), reason: 'LIVENESS: the rows were laid');
    expect(
      four.track,
      two.track,
      reason: 'two seats more ask the rows two times more, and lay them no '
          'more',
    );
  });
}
