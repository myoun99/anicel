import 'dart:async';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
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
import 'package:anicel/src/services/playback/frame_demand.dart'
    show FrameGhosts, PlayingDemand;
import 'package:anicel/src/services/playback/playback_lap.dart';
import 'package:anicel/src/services/step_aside.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/frame_pictures.dart';
import 'package:anicel/src/ui/session/playback_cache_budget.dart';

import '../../helpers/draw_on_current_frame.dart';

/// 🚨A cut's frames are not read for the first time in one turn (card
/// opening-a-cut-holds-the-ui-before-the-band-starts, 2026-12-19): a frame
/// read is its tree stacked and signed ([FramePictures.keysSigned]), and
/// what the playback pictures' room is asked by is hundreds of them. 🔬Main
/// PC, profile, S5_BA cuts 352 · 353 · 354 stood on: the event loop stopped
/// 42–49 ms as the warmer asked the room for its first picture.
///
/// A turn's work is taken to be nothing here ([aTurnsWork]), so each turn
/// reads the one step it may not go without: the frame, its onion's ghosts
/// and its name tags — three pictures.
void main() {
  opensTheEnginesScreens();
  const canvasSize = CanvasSize(width: 8, height: 8);
  const frames = 24;
  const aStep = 3;

  setUp(() {
    final was = aTurnsWork;
    // The suite's own check signs a frame kept again as it is handed out,
    // which would be counted here as read.
    final checked = debugCheckFrameStanding;
    aTurnsWork = Duration.zero;
    debugCheckFrameStanding = false;
    addTearDown(() {
      aTurnsWork = was;
      debugCheckFrameStanding = checked;
    });
  });

  /// Draws on the cel of the frame [at].
  void ink(EditorSessionManager s, int at) => inkCel(
    s,
    s.brushFrameKeyForCut(
      s.requireActiveCut,
      const LayerId('layer'),
      PictureId.first(FrameId('$at')),
    ),
    canvasSize: canvasSize,
    at: CanvasPoint(x: 4, y: 4),
    size: 4,
  );

  /// A cut of [frames] frames, a cel each — drawn where [inked], so each
  /// frame shows a picture of its own; else none shows any, and a walk goes
  /// by one step alone.
  EditorSessionManager session({required bool inked}) {
    final s = EditorSessionManager(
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
                duration: frames,
                canvasSize: canvasSize,
                layers: [
                  Layer(
                    id: const LayerId('layer'),
                    name: 'A',
                    frames: [
                      for (var at = 0; at < frames; at += 1)
                        Frame(id: FrameId('$at'), duration: 1),
                    ],
                    timeline: {
                      for (var at = 0; at < frames; at += 1)
                        at: TimelineExposure.drawing(FrameId('$at'), length: 1),
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    if (inked) {
      for (var at = 0; at < frames; at += 1) {
        ink(s, at);
      }
    }
    // A hand on: the warmer follows the cut and reads nothing of it, so
    // what is read here is what the test asks for.
    s.playbackRig.prerenderScheduler.beginInputHold();
    addTearDown(s.playbackRig.prerenderScheduler.endInputHold);
    s.warmActiveCut();
    return s;
  }

  PlaybackCacheBudget budgetOf(EditorSessionManager s) =>
      s.playbackRig.playbackCache;
  FramePictures picturesOf(EditorSessionManager s) =>
      s.playbackRig.framePictures;

  /// What the room is asked as the walk makes its first picture.
  void askTheRoom(EditorSessionManager s) => picturesOf(s).walkingOnce(() {
    budgetOf(s).letGoPastTheWindow(bytes: 10, step: 0, from: 0);
    budgetOf(s).makeRoomFor(bytes: 10, step: 0);
  });

  for (final inked in [true, false]) {
    final of = inked ? 'a picture a frame' : 'frames that show nothing';

    test('🚨what the room is asked by is read a step a turn, and the room '
        'then reads none — $of', () async {
      final bare = session(inked: inked);
      addTearDown(bare.dispose);
      final unread = picturesOf(bare).keysSigned;
      askTheRoom(bare);
      expect(
        picturesOf(bare).keysSigned - unread,
        greaterThanOrEqualTo(frames),
        reason: '⛔premise: asked unread, the room reads the cut in one go',
      );

      final s = session(inked: inked);
      addTearDown(s.dispose);
      final pictures = picturesOf(s);
      final turns = <int>[];
      var signed = pictures.keysSigned;
      void turnOver() {
        turns.add(pictures.keysSigned - signed);
        signed = pictures.keysSigned;
      }

      final whole = await budgetOf(s).readAhead(
        bytes: 10,
        from: 0,
        aside: () async {
          turnOver();
          return true;
        },
      );
      turnOver();
      expect(whole, isTrue);
      expect(turns.reduce((a, b) => a + b), greaterThanOrEqualTo(frames));
      // ⛔Mutation: asked of the steps that show no picture first alone →
      // the cut with a picture a frame is read in one turn.
      expect(turns.every((read) => read <= aStep), isTrue, reason: '$turns');

      askTheRoom(s);
      expect(pictures.keysSigned - signed, 0);
    });
  }

  test('a room that holds a few is read no further than it could hold',
      () async {
    final s = session(inked: true);
    addTearDown(s.dispose);
    final pictures = picturesOf(s);
    budgetOf(s).debugSetPlaybackCacheBudgetBytes(50);
    final signed = pictures.keysSigned;
    await budgetOf(s).readAhead(bytes: 10, from: 0, aside: () async => true);
    final read = pictures.keysSigned - signed;
    expect(read, inInclusiveRange(5, 6 * aStep), reason: 'five of ten fit');

    askTheRoom(s);
    expect(pictures.keysSigned - signed, read);
  });

  // Card a-long-films-conte-play-stands-still-as-the-window-is-let-go-past
  // (2026-12-24): read once a walk, by what its first picture weighed.
  test('🚨a room is said to be read as far as a picture of that weight '
      'reaches in it, and no further', () async {
    final s = session(inked: true);
    addTearDown(s.dispose);
    final pictures = picturesOf(s);
    final budget = budgetOf(s)..debugSetPlaybackCacheBudgetBytes(50);
    Future<void> readAhead(int bytes) =>
        budget.readAhead(bytes: bytes, from: 0, aside: () async => true);

    final signed = pictures.keysSigned;
    expect(budget.isReadAhead(bytes: 10, from: 0), isFalse);
    expect(
      pictures.keysSigned - signed,
      lessThanOrEqualTo(aStep),
      reason: 'looking reads a turn\'s work at the most',
    );

    await readAhead(10);
    final read = pictures.keysSigned;
    expect(budget.isReadAhead(bytes: 10, from: 0), isTrue);
    expect(pictures.keysSigned, read, reason: 'and found read, none');
    expect(
      budget.isReadAhead(bytes: 5, from: 0),
      isFalse,
      reason: 'ten of five fit where five of ten did',
    );
    await readAhead(5);
    expect(budget.isReadAhead(bytes: 5, from: 0), isTrue);

    s.layerSwitches.setAllLayersVisibility(false);
    s.warmActiveCut();
    expect(budget.isReadAhead(bytes: 5, from: 0), isFalse, reason: 'an edit');
  });

  test('🚨a walk that starts farther on is read as far again: what comes '
      'before its first picture weighs nothing', () async {
    final s = session(inked: true);
    addTearDown(s.dispose);
    final budget = budgetOf(s)..debugSetPlaybackCacheBudgetBytes(50);
    await budget.readAhead(bytes: 10, from: 0, aside: () async => true);
    expect(budget.isReadAhead(bytes: 10, from: 0), isTrue);
    expect(budget.isReadAhead(bytes: 10, from: 5), isFalse);
  });

  test('🚨a walk reads a stretch of frames that show the same by its first '
      'alone', () async {
    final s = session(inked: true);
    addTearDown(s.dispose);
    final asked = <int>[];
    final held = PlayingDemand(
      lap: const PlaybackLap.whole(frames),
      loops: () => true,
      playhead: () => 0,
      picturesOf: (frame) {
        asked.add(frame);
        return [(
          cut: s.requireActiveCut,
          frameIndex: frame ~/ 6 * 6,
          paintPaper: true,
          ghosts: FrameGhosts.none,
        )];
      },
      alikeTo: (frame) => (frame ~/ 6 + 1) * 6,
      playlistFrameOf: (cutId, frameIndex) => frameIndex,
    );
    expect(
      picturesOf(s).windowOf(held, room: 1000, toComeWeighs: 10),
      isNull,
      reason: '⛔premise: the room holds every step',
    );
    expect(asked, [0, 6, 12, 18]);
  });


  test('a room no walk follows has nothing to read', () async {
    final s = session(inked: true);
    addTearDown(s.dispose);
    s.playbackRig.prerenderScheduler.cancel();
    expect(budgetOf(s).isReadAhead(bytes: 10, from: 0), isTrue);
  });

  test('🚨a reading told to stop stops there, and one begun again goes on '
      'from what is read', () async {
    final s = session(inked: true);
    addTearDown(s.dispose);
    final pictures = picturesOf(s);
    final signed = pictures.keysSigned;
    expect(
      await budgetOf(s).readAhead(
        bytes: 10,
        from: 0,
        aside: () async => false,
      ),
      isFalse,
    );
    expect(pictures.keysSigned - signed, lessThanOrEqualTo(aStep));

    expect(
      await budgetOf(s).readAhead(
        bytes: 10,
        from: 0,
        aside: () async => true,
      ),
      isTrue,
    );
    final read = pictures.keysSigned - signed;
    askTheRoom(s);
    expect(pictures.keysSigned - signed, read);
  });

  test('an edit between two turns ends the reading: what was read went '
      'with the tree it was read of', () async {
    final s = session(inked: true);
    addTearDown(s.dispose);
    final pictures = picturesOf(s);
    final signed = pictures.keysSigned;
    var asides = 0;
    expect(
      await budgetOf(s).readAhead(
        bytes: 10,
        from: 0,
        aside: () async {
          asides += 1;
          if (asides == 2) {
            s.layerSwitches.setAllLayersVisibility(false);
          }
          return true;
        },
      ),
      isTrue,
    );
    expect(asides, 2);
    expect(pictures.keysSigned - signed, lessThanOrEqualTo(2 * aStep));
  });

  // Card reading-a-cuts-frames-ahead-goes-by-the-cels-of-its-first-turn
  // (2026-12-20): a cel made between two turns moves no tree.
  test('🚨a cel drawn between two turns is read as it stands then, where the '
      'frame it is on was read before', () async {
    final s = session(inked: true);
    addTearDown(s.dispose);
    final pictures = picturesOf(s);
    askTheRoom(s);
    final signed = pictures.keysSigned;
    var asides = 0;
    expect(
      await budgetOf(s).readAhead(
        bytes: 10,
        from: 0,
        aside: () async {
          asides += 1;
          if (asides == 2) {
            ink(s, frames - 1);
          }
          return true;
        },
      ),
      isTrue,
    );
    expect(asides, greaterThan(2), reason: '⛔premise: read on past it');
    final read = pictures.keysSigned - signed;
    expect(read, greaterThan(0), reason: 'the frame drawn on is read anew');
    askTheRoom(s);
    expect(pictures.keysSigned - signed, read, reason: 'and stands read');
  });

  // What a panel's shot leaves: the shot follows the edit, and the edit let
  // go of every frame read.
  test('🚨a shot done with its picture asks whether a step wants it a step '
      'a turn', () async {
    final wasAside = stepsAsideToTheEventLoop;
    stepsAsideToTheEventLoop = true;
    addTearDown(() => stepsAsideToTheEventLoop = wasAside);
    final s = session(inked: true);
    addTearDown(s.dispose);
    final pictures = picturesOf(s);
    final frame = (
      cut: s.requireActiveCut,
      frameIndex: frames - 1,
      paintPaper: true,
      ghosts: FrameGhosts.none,
    );
    await pictures.make(frame, shouldAbort: () => false);
    final key = pictures.keyOf(frame);
    final store = s.renderCaches.framePictureStore;
    s.layerSwitches.setAllLayersVisibility(false);
    s.warmActiveCut();
    expect(store.holds(key), isTrue, reason: '⛔premise: made, and held');

    var signed = pictures.keysSigned;
    final first = signed;
    final turns = <int>[];
    var over = false;
    unawaited(budgetOf(s).letGoUnwanted(key).whenComplete(() => over = true));
    while (!over) {
      await Future<void>.delayed(Duration.zero);
      turns.add(pictures.keysSigned - signed);
      signed = pictures.keysSigned;
    }
    expect(signed - first, greaterThanOrEqualTo(frames));
    // Two of its turns at most between two of these.
    expect(turns.every((read) => read <= 2 * aStep), isTrue, reason: '$turns');
    expect(store.holds(key), isFalse, reason: 'no step wants the cut it was');
  });

  test('a shot done with a picture the next step wants reads as far as that '
      'step', () async {
    final s = session(inked: true);
    addTearDown(s.dispose);
    final pictures = picturesOf(s);
    final frame = (
      cut: s.requireActiveCut,
      frameIndex: 0,
      paintPaper: true,
      ghosts: FrameGhosts.none,
    );
    await pictures.make(frame, shouldAbort: () => false);
    final key = pictures.keyOf(frame);
    final signed = pictures.keysSigned;
    await budgetOf(s).letGoUnwanted(key);
    expect(pictures.keysSigned - signed, lessThanOrEqualTo(aStep));
    expect(s.renderCaches.framePictureStore.holds(key), isTrue);
  });
}
