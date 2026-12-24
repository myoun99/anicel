import 'dart:async';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/services/playback/playback_lap.dart';
import 'package:anicel/src/services/step_aside.dart';
import 'package:anicel/src/ui/playback/playback_pictures.dart';
import 'package:anicel/src/ui/playback/playback_prerender_scheduler.dart';
import 'package:anicel/src/ui/quiet_turns.dart';

/// Pictures weighed only when the test weighs them, and landed only when
/// it lands them: each frame's a part of its own.
final class _WeighedPictures implements PlaybackPictures {
  final Set<int> made = {};
  final Map<int, Completer<int>> _weighs = {};
  final Map<int, Completer<bool>> _landings = {};

  /// The frames asked their weight and not told it yet, and those being
  /// made, in the order asked.
  List<int> get weighing => _weighs.keys.toList();
  List<int> get making => _landings.keys.toList();

  void weigh(int frame, int bytes) => _weighs.remove(frame)!.complete(bytes);

  void land(int frame) {
    made.add(frame);
    _landings.remove(frame)!.complete(true);
  }

  /// The frames given up on ([noteFailure]), in order: passed, as the
  /// pictures pass one at the content it threw at.
  final List<int> failed = [];

  @override
  bool has(DemandedPicture picture) =>
      made.contains(picture.frameIndex) || failed.contains(picture.frameIndex);

  @override
  Set<Object> partsToMake(DemandedPicture picture) =>
      has(picture) ? const {} : {picture.frameIndex};

  /// How many times a frame was asked where it stands.
  int stood = 0;

  @override
  PictureStanding standingOf(DemandedPicture picture) {
    stood += 1;
    return (
      state: has(picture) ? PictureState.there : PictureState.toCome,
      cannotRead: false,
    );
  }

  @override
  void noteFailure(DemandedPicture picture, {Object? error}) =>
      failed.add(picture.frameIndex);

  @override
  Future<int> bytesToMake(DemandedPicture picture) =>
      (_weighs[picture.frameIndex] = Completer<int>()).future;

  @override
  Future<void> readIn(DemandedPicture picture) async {}

  @override
  void rest() {}

  /// Whether the walk is inside [walkingOnce].
  bool walking = false;

  @override
  T walkingOnce<T>(T Function() walks) {
    walking = true;
    try {
      return walks();
    } finally {
      walking = false;
    }
  }

  @override
  bool get roomToAskAhead => true;

  @override
  int weighNew(DemandedPicture picture, Set<Object> seen) => 0;

  @override
  Future<bool> make(
    DemandedPicture picture, {
    required bool Function() shouldAbort,
    bool Function() due = notDue,
  }) => (_landings[picture.frameIndex] = Completer<bool>()).future;
}

/// A room that keeps what it was asked, and has room for the steps [has]
/// says.
final class _Room implements PictureRoom {
  final List<({int bytes, int step})> asked = [];
  bool Function(int step) has = (_) => true;

  /// Each ask, and whether the pictures were walking once as it came
  /// ([walking]).
  final List<({String ask, bool once})> asks = [];
  bool Function() walking = () => false;

  @override
  int get bytes => 1 << 30;

  @override
  bool makeRoomFor({required int bytes, required int step}) {
    asked.add((bytes: bytes, step: step));
    asks.add((ask: 'room', once: walking()));
    return has(step);
  }

  /// Whether what it goes by is read — as a reading that goes through
  /// leaves it.
  bool read = false;

  /// What it was asked whether it was read for, and whether the pictures
  /// were walking once as it was.
  final List<({int bytes, int from, bool once})> looked = [];

  @override
  bool isReadAhead({required int bytes, required int from}) {
    looked.add((bytes: bytes, from: from, once: walking()));
    return read;
  }

  /// Whether it is read through, each time it is asked to read ahead.
  bool Function() readsThrough = () => true;

  /// What the walk handed it to step aside by, the last time.
  late Future<bool> Function() stepsAside;

  @override
  Future<bool> readAhead({
    required int bytes,
    required int from,
    required Future<bool> Function() aside,
  }) async {
    asks.add((ask: 'read', once: walking()));
    stepsAside = aside;
    return read = readsThrough();
  }

  @override
  void letGoPastTheWindow({
    required int bytes,
    required int step,
    required int from,
  }) => asks.add((ask: 'past', once: walking()));
}

/// 🚨A picture asked for ahead is on its way from the ask, and asks its
/// room once it is weighed (F-610, 2026-11-19): a picture's weight is told
/// by the engine's thread, behind the pictures asked for before it
/// (`PlaybackPictures.bytesToMake`) — a cut's second weighed against its
/// first —, so the walk's ask ahead waits for none of it. ↩️Its room was
/// made as it was asked for, by a weight counted where it was asked: every
/// tile its plan lays on, several times what it comes to weigh.
void main() {
  final cut = Cut(
    id: const CutId('c'),
    name: 'c',
    duration: 8,
    canvasSize: const CanvasSize(width: 4, height: 4),
    layers: const [],
  );

  /// The warmer [walking] made last.
  late PlaybackPrerenderScheduler walker;

  (_WeighedPictures, _Room) walking({Set<int> made = const {}}) {
    final pictures = _WeighedPictures()..made.addAll(made);
    final room = _Room()..walking = () => pictures.walking;
    final scheduler = walker = PlaybackPrerenderScheduler(
      pictures: pictures,
      resolveCut: (_) => cut,
      room: room,
    );
    addTearDown(scheduler.dispose);
    scheduler.follow(
      PlayingDemand(
        lap: const PlaybackLap.whole(8),
        loops: () => true,
        playhead: () => 0,
        picturesOf: (frame) => [(
          cut: cut,
          frameIndex: frame,
          paintPaper: true,
          ghosts: FrameGhosts.none,
        )],
        playlistFrameOf: (_, frame) => frame,
      ),
    );
    return (pictures, room);
  }

  test('🚨asked for ahead, a picture takes its place before it is weighed '
      '— no more are asked for than may be on their way — and asks its '
      'room once its weight is told: for all that is being made as well',
      () async {
    final (pictures, room) = walking();
    await pumpEventQueue();
    expect(pictures.weighing, [0], reason: 'the walk weighs its own first');
    expect(room.asked, isEmpty);

    pictures.weigh(0, 10);
    await pumpEventQueue();
    expect(room.asked, [(bytes: 10, step: 0)]);
    expect(pictures.making, [0]);
    expect(
      pictures.weighing,
      [1, 2],
      reason: 'the two ahead are on their way: weighed, and no third asked',
    );

    pictures.weigh(1, 3);
    await pumpEventQueue();
    expect(
      room.asked.last,
      (bytes: 13, step: 1),
      reason: 'the walk\'s own is being made still',
    );
    expect(pictures.making, [0, 1]);

    pictures.weigh(2, 4);
    await pumpEventQueue();
    expect(
      room.asked.last,
      (bytes: 17, step: 2),
      reason: 'and the one ahead whose room is made',
    );
    expect(pictures.making, [0, 1, 2]);
    expect(pictures.weighing, isEmpty, reason: 'two ahead: no third');
  });

  // `FramePictures.walkingOnce`: the two walks of each picture the walk
  // makes read each frame once.
  test('the walk asks the room past the window and for its own picture in '
      'one stretch of walks', () async {
    final (pictures, room) = walking();
    await pumpEventQueue();
    pictures.weigh(0, 10);
    await pumpEventQueue();
    expect(room.asks.skip(1).take(2).toList(), [
      (ask: 'past', once: true),
      (ask: 'room', once: true),
    ]);
  });

  // opening-a-cut-holds-the-ui-before-the-band-starts (2026-12-19): what the
  // room goes by is read over turns before it is asked. ↩️Once a walk, as
  // far as its first picture's weight had it: a lighter one's window
  // reached further, and read the rest in the turn that asked (card
  // a-long-films-conte-play-stands-still-as-the-window-is-let-go-past).
  test('🚨what the room goes by is read ahead before it is asked, each time '
      'it is found unread — and no other', () async {
    final (pictures, room) = walking();
    int asked(String what) => room.asks.where((ask) => ask.ask == what).length;

    /// [frame], asked for ahead, not weighed: the walk comes to it as
    /// [before] lands, and asks for it as its own.
    Future<void> itsOwnAfter(int before, int frame) async {
      pictures._weighs.remove(frame)!.completeError(StateError('not weighed'));
      await pumpEventQueue();
      pictures.land(before);
      await pumpEventQueue();
      pictures.weigh(frame, 3);
      await pumpEventQueue();
    }

    await pumpEventQueue();
    pictures.weigh(0, 10);
    await pumpEventQueue();
    expect(room.asks.first, (ask: 'read', once: false));
    expect((asked('read'), asked('past')), (1, 1));
    expect(
      room.looked,
      [(bytes: 10, from: 0, once: true)],
      reason: 'looked at by what the picture weighs, in the one stretch of '
          'walks the room is asked in',
    );

    await itsOwnAfter(0, 1);
    expect((asked('read'), asked('past')), (1, 2));
    expect(room.looked.last, (bytes: 3, from: 0, once: true));

    room.read = false;
    await itsOwnAfter(1, 2);
    expect((asked('read'), asked('past')), (2, 3));
  });

  test('🚨a room whose reading was stopped is not asked: the walk comes '
      'round, and reads again before it asks', () async {
    final (pictures, room) = walking();
    final answers = [false, true].iterator;
    room.readsThrough = () => (answers..moveNext()).current;
    await pumpEventQueue();
    pictures.weigh(0, 10);
    await pumpEventQueue();
    expect(room.asks, [(ask: 'read', once: false)]);
    expect(pictures.making, isEmpty);

    pictures.weigh(0, 10);
    await pumpEventQueue();
    expect(
      [for (final (:ask, once: _) in room.asks.take(4)) ask],
      ['read', 'read', 'past', 'room'],
    );
    expect(pictures.making, [0]);
  });

  test('🚨a reading for the hand\'s own cut stops as a hand comes down; a '
      'run\'s goes on; and either stops once the walk is over', () async {
    final (pictures, room) = walking();
    final scheduler = walker;
    await pumpEventQueue();
    pictures.weigh(0, 10);
    await pumpEventQueue();
    scheduler.beginInputHold();
    expect(await room.stepsAside(), isTrue, reason: 'a run that plays');
    scheduler
      ..endInputHold()
      ..cancel();
    expect(await room.stepsAside(), isFalse, reason: 'the run is over');

    room.asks.clear();
    room.read = false;
    scheduler.requestWarmCut(cutId: cut.id);
    for (var turn = 0; room.asks.isEmpty && turn < 400; turn += 1) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      if (pictures.weighing.contains(0)) {
        pictures.weigh(0, 10);
      }
    }
    expect(room.asks.first.ask, 'read', reason: '⛔premise: the warm asked');
    expect(await room.stepsAside(), isTrue);
    scheduler.beginInputHold();
    expect(await room.stepsAside(), isFalse, reason: 'a hand is down');
    scheduler.endInputHold();
  });

  test('🚨a walk over pictures already there passes a turn\'s work of them '
      'at a time', () async {
    final was = aTurnsWork;
    aTurnsWork = Duration.zero;
    addTearDown(() => aTurnsWork = was);
    final (pictures, _) = walking(
      made: {for (var frame = 0; frame < 8; frame += 1) frame},
    );
    var stood = pictures.stood;
    final turns = <int>[];
    for (var turn = 0; turn < 24; turn += 1) {
      await Future<void>.delayed(Duration.zero);
      turns.add(pictures.stood - stood);
      stood = pictures.stood;
    }
    expect(turns.reduce((a, b) => a + b), greaterThanOrEqualTo(8));
    // The step it stands on and the one the walk starts on, twice at most
    // between two of these.
    expect(turns.every((asked) => asked <= 4), isTrue, reason: '$turns');
  });

  test('🚨weighed once the walk\'s own has landed, a picture ahead asks '
      'room for itself alone: what landed is the room\'s to count', () async {
    final (pictures, room) = walking();
    await pumpEventQueue();
    pictures.weigh(0, 10);
    await pumpEventQueue();
    pictures.land(0);
    await pumpEventQueue();
    expect(
      pictures.weighing,
      [1, 2, 3],
      reason: '⛔premise: the walk waits for the first ahead, and asks past it',
    );

    pictures.weigh(1, 3);
    await pumpEventQueue();

    expect(room.asked.last, (bytes: 3, step: 1));
    expect(pictures.making, [1]);
  });

  test('🚨with no room for a picture ahead once it is weighed, it is not '
      'made — nor the one asked for after it in the same ask, which asks '
      'no room', () async {
    final (pictures, room) = walking();
    room.has = (step) => step != 1;
    await pumpEventQueue();
    pictures.weigh(0, 10);
    await pumpEventQueue();
    expect(pictures.weighing, [1, 2], reason: '⛔premise: two ahead');

    pictures.weigh(1, 3);
    await pumpEventQueue();
    pictures.weigh(2, 4);
    await pumpEventQueue();

    expect(room.asked, [(bytes: 10, step: 0), (bytes: 13, step: 1)]);
    expect(pictures.making, [0]);
  });

  // 🚨검증/서피스 12-18 16:24: a cel whose shell read its kept bytes again
  // while the run's room was held threw out of the walk's own weighing —
  // the walk gone, the throw heard by no one.
  test('🚨the walk\'s own picture that will not be weighed is given up on '
      'and said — and the walk goes on', () async {
    final reported = <Object>[];
    final was = FlutterError.onError;
    FlutterError.onError = (details) => reported.add(details.exception);
    addTearDown(() => FlutterError.onError = was);
    final (pictures, _) = walking();
    await pumpEventQueue();
    expect(pictures.weighing, [0], reason: '⛔premise');

    pictures._weighs.remove(0)!.completeError(StateError('would not read'));
    await pumpEventQueue();

    // ⛔Mutation: unguarded → the walk ends, nothing noted or said.
    expect(pictures.failed, [0]);
    expect(reported, [isA<StateError>()]);
    expect(pictures.weighing, [1], reason: 'the walk goes on');
  });

  test('a picture ahead that will not be weighed is one not asked for: the '
      'walk goes on, and weighs it itself where it gets to it', () async {
    final (pictures, room) = walking();
    await pumpEventQueue();
    pictures.weigh(0, 10);
    await pumpEventQueue();

    pictures._weighs.remove(1)!.completeError(StateError('not weighed'));
    await pumpEventQueue();
    expect(pictures.making, [0], reason: 'not made');
    pictures.weigh(2, 4);
    await pumpEventQueue();
    expect(room.asked.last, (bytes: 14, step: 2), reason: 'the next is');

    pictures.land(0);
    await pumpEventQueue();
    expect(
      pictures.weighing,
      contains(1),
      reason: 'the walk has come to it, and asks its weight itself',
    );
  });
}
