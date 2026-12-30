import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/playback/cut_composite_structure.dart';
import 'package:anicel/src/services/step_aside.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/playback_cache_budget.dart';
import 'package:anicel/src/ui/storyboard_playhead_mapping.dart';

import '../../helpers/draw_on_current_frame.dart' show inkCel;

/// 🗣️opening-a-cut-holds-the-ui-before-the-band-starts-Q1 = later (유저
/// 2026-12-18): a ready bar's ask lays no tree. The bar a cut is first
/// stood on says the tail past its drawings at once, and learns the rest a
/// turn's work at a time between frames — a stretch of nothing between two
/// blocks turns ready a few frames late. 🔬Why: the bars learned the window
/// in their paint, 18% of the frame that first stood on a cut (main PC,
/// profile, S5_BA cuts 352 · 353 · 354).
///
/// And an edit — a new cut — keeps the bar it had till the new cut is
/// learned (the same -Q1: 「새로 알 때까지 앞의 띠를 그대로」), not out and
/// back on.
void main() {
  const canvasSize = CanvasSize(width: 8, height: 8);

  EditorSessionManager bare({bool keyed = false}) => EditorSessionManager(
    initialProject: Project(
      id: const ProjectId('project'),
      name: 'P',
      createdAt: DateTime.utc(2026),
      tracks: [
        Track(
          id: const TrackId('track'),
          name: 'T',
          cuts: [
            Cut(
              id: const CutId('cut'),
              name: '1',
              duration: 40,
              canvasSize: canvasSize,
              layers: [
                Layer(
                  id: const LayerId('layer'),
                  name: 'A',
                  transformTrack: keyed
                      ? TransformTrack(
                          keyframes: {
                            0: TransformPose(center: CanvasPoint(x: 4, y: 4)),
                          },
                        )
                      : null,
                  frames: [Frame(id: const FrameId('a'), duration: 1)],
                  timeline: {
                    0: const TimelineExposure.drawing(FrameId('a'), length: 10),
                    20: const TimelineExposure.drawing(
                      FrameId('a'),
                      length: 10,
                    ),
                  },
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  );

  /// Two blocks of one inked cel with a hole between them — frames 10–19
  /// show nothing — and nothing past frame 30. The blocks wait for their
  /// picture; the hole and the tail are ready by definition. [keyed], its
  /// row could move at any frame, and each is learned by itself.
  EditorSessionManager session({bool keyed = false}) {
    final s = bare(keyed: keyed);
    inkCel(
      s,
      s.brushFrameKeyForCut(
        s.requireActiveCut,
        const LayerId('layer'),
        const PictureId.first(FrameId('a')),
      ),
      canvasSize: canvasSize,
      at: CanvasPoint(x: 4, y: 4),
      size: 4,
    );
    return s;
  }

  /// The budget under test, held BY ITS OWN TYPE so the mutation campaign
  /// finds this file as its witness.
  PlaybackCacheBudget budgetOf(EditorSessionManager s) =>
      s.playbackRig.playbackCache;

  const theHole = (startIndex: 10, endIndexExclusive: 20, unreadable: false);
  const theTail = (startIndex: 30, endIndexExclusive: 40, unreadable: false);

  test('🚨the bar a cut is first stood on lays no tree: it says the tail, '
      'and the hole between the blocks a step aside later', () async {
    final s = session();
    addTearDown(s.dispose);
    final budget = budgetOf(s);
    var heard = 0;
    budget.readinessMoved.addListener(() => heard += 1);
    final laid = debugCompositeStructureFramesResolved;

    expect(budget.playbackReadyRuns(0, 40), [theTail]);
    expect(
      debugCompositeStructureFramesResolved - laid,
      0,
      reason: 'the ask is a paint\'s: it learns nothing there',
    );

    await pumpEventQueue(times: 50);

    expect(
      debugCompositeStructureFramesResolved - laid,
      3,
      reason: 'a block, the hole and a block: one frame of each',
    );
    expect(heard, greaterThan(0), reason: 'the bars are told to read again');
    expect(budget.playbackReadyRuns(0, 40), [theHole, theTail]);
  });

  // 🔬2026-12-19, main PC, profile, S5_BA cut 354 stood on for the first
  // time: learned a chunk in one go, the event loop stopped 20–23 ms a chunk.
  test('🚨a turn learns no more than its work, and the bars are told once '
      'the chunk is whole', () async {
    final wasWork = aTurnsWork;
    final wasAside = stepsAsideToTheEventLoop;
    aTurnsWork = Duration.zero;
    stepsAsideToTheEventLoop = true;
    addTearDown(() {
      aTurnsWork = wasWork;
      stepsAsideToTheEventLoop = wasAside;
    });
    final s = session(keyed: true);
    addTearDown(s.dispose);
    final budget = budgetOf(s);
    var heard = 0;
    budget.readinessMoved.addListener(() => heard += 1);
    expect(budget.playbackReadyRuns(0, 40), [theTail]);

    var laid = debugCompositeStructureFramesResolved;
    final first = laid;
    final turns = <int>[];
    while (heard == 0) {
      await Future<void>.delayed(Duration.zero);
      turns.add(debugCompositeStructureFramesResolved - laid);
      laid = debugCompositeStructureFramesResolved;
      if (heard == 0) {
        expect(budget.playbackReadyRuns(0, 40), [theTail]);
      }
    }
    expect(laid - first, 30);
    // Two of its turns at most between two of these.
    expect(turns.every((learned) => learned <= 2), isTrue, reason: '$turns');
    expect(budget.playbackReadyRuns(0, 40), [theHole, theTail]);
  });

  // 🔬2026-12-27, test VM: told of each chunk, the film's bar counted all
  // its cuts once per cut — 43.9 s of counting over 400 cuts, 10.0 over 200.
  test('🚨a film learned tells its bar as its chunks double, not of each — '
      'of the first at once, and of the last', () async {
    // The first cut four chunks long, the rest one each.
    const cuts = 100;
    const long = 256;
    const end = long + (cuts - 1) * 4;
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('film'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'T',
            cuts: [
              for (var n = 0; n < cuts; n += 1)
                Cut(
                  id: CutId('cut$n'),
                  name: '$n',
                  duration: n == 0 ? long : 4,
                  canvasSize: canvasSize,
                  layers: [
                    Layer(
                      id: LayerId('layer$n'),
                      name: 'A',
                      frames: [Frame(id: FrameId('a$n'), duration: 1)],
                      timeline: {
                        for (final at in n == 0 ? [0, 100, 200] : [0])
                          at: TimelineExposure.drawing(
                            FrameId('a$n'),
                            length: 2,
                          ),
                      },
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
    addTearDown(s.dispose);
    final budget = budgetOf(s);
    int learnedChunks() {
      var learned = 0;
      for (final cut in s.repository.requireProject().tracks.single.cuts) {
        for (var at = 0; at < cut.duration; at += 64) {
          if (knownCompositeStructureSpansIn(
            cut,
            start: at,
            end: at + 4,
          ).learned) {
            learned += 1;
          }
        }
      }
      return learned;
    }

    final toldAt = <int>[];
    budget.readinessMoved.addListener(() {
      toldAt.add(learnedChunks());
      storyboardReadyRuns(s, 0, end);
    });

    storyboardReadyRuns(s, 0, end);
    await pumpEventQueue(times: cuts * 10);

    expect(toldAt, [1, 2, 4, 8, 16, 32, 64, 103]);

    // And the next learning begins anew: of an edit's cut, the first chunk
    // is told at once too.
    toldAt.clear();
    s.layerSwitches.setAllLayersVisibility(false);
    expect(learnedChunks(), 99, reason: '⛔premise: a new cut, not learned');
    storyboardReadyRuns(s, 0, end);
    await pumpEventQueue(times: 100);
    expect(toldAt, [100, 101, 103]);
  });

  test('🚨an edit keeps the bar it had till the cut it makes is learned — '
      'not out and back on', () async {
    final s = session();
    addTearDown(s.dispose);
    final budget = budgetOf(s);
    budget.playbackReadyRuns(0, 40);
    await pumpEventQueue(times: 50);
    expect(budget.playbackReadyRuns(0, 40), [theHole, theTail]);
    final before = s.requireActiveCut;

    s.layerSwitches.setAllLayersVisibility(false);
    expect(identical(s.requireActiveCut, before), isFalse, reason: 'a new cut');
    final laid = debugCompositeStructureFramesResolved;

    expect(
      budget.playbackReadyRuns(0, 40),
      [(startIndex: 0, endIndexExclusive: 40, unreadable: false)],
      reason: 'the spans of the cut before it, each asked of this one — '
          'every frame hidden shows nothing, so every span is ready',
    );
    expect(debugCompositeStructureFramesResolved - laid, 0);
    expect(
      knownCompositeStructureSpansIn(
        s.requireActiveCut,
        start: 0,
        end: 40,
      ).learned,
      isFalse,
      reason: '⛔CONTROL: what the bar said was not learned of this cut',
    );

    await pumpEventQueue(times: 50);

    expect(knownCompositeStructureSpansIn(
      s.requireActiveCut,
      start: 0,
      end: 40,
    ).learned, isTrue);
    expect(
      budget.playbackReadyRuns(0, 40),
      [(startIndex: 0, endIndexExclusive: 40, unreadable: false)],
    );
  });
}
