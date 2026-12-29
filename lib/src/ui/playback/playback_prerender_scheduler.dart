import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/cut_warm_extent.dart';
import '../../models/onion_skin_settings.dart';
import '../../services/playback/frame_demand.dart';
import '../../services/step_aside.dart' show TurnOfWork;
import '../../core/dev_profile.dart';
import '../debug/playhead_trace.dart';
import '../debug/warm_steps.dart';
import 'picture_failure_report.dart';
import 'playback_pictures.dart';

/// How much of what is wanted is composited already.
@immutable
class PrerenderProgress {
  const PrerenderProgress({required this.cached, required this.total});

  static const none = PrerenderProgress(cached: 0, total: 0);

  /// The frames on from where the walk starts whose pictures are there.
  final int cached;

  /// The frames the walk expects to get there: every one wanted as far as
  /// its steps ahead ([PlaybackPrerenderScheduler.stepsAhead]), or — when
  /// the allowance holds fewer — as many as fit. It is [cached] once the
  /// walk has nothing left to make.
  final int total;

  bool get isComplete => cached >= total;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PrerenderProgress &&
          other.cached == cached &&
          other.total == total;

  @override
  int get hashCode => Object.hash(cached, total);

  @override
  String toString() => 'PrerenderProgress($cached/$total)';
}

/// The room playback's pictures have, asked by their maker before it makes
/// one — and again once it has landed ([PlaybackPrerenderScheduler._landed]).
abstract interface class PictureRoom {
  /// The bytes pictures may hold now.
  int get bytes;

  /// Makes room for a picture of [bytes] that is wanted [step] steps on, by
  /// letting go of pictures wanted LATER than it — never of one wanted
  /// sooner, nor of one a screen shows. False when that leaves no room.
  bool makeRoomFor({required int bytes, required int step});

  /// Whether what [makeRoomFor] and [letGoPastTheWindow] go by is read —
  /// but for no more than they may read in the turn that asks them
  /// ([readAhead]).
  bool isReadAhead({required int bytes, required int from});

  /// Reads what [makeRoomFor] and [letGoPastTheWindow] go by, over turns,
  /// [aside] between two — the steps wanted as far as the room could hold
  /// them, a picture still to come from [from] on weighed as [bytes]: asked
  /// before a walk asks either, they find it read. False where [aside] said
  /// to stop.
  Future<bool> readAhead({
    required int bytes,
    required int from,
    required Future<bool> Function() aside,
  });

  /// Where the room holds less than every step wanted: lets go of every
  /// picture past the window it holds — the steps from the playhead on as
  /// far as their pictures fit, one still to come from [from] on weighed
  /// as [bytes] —, never of one wanted at or before [step] (the walk's
  /// own), nor of one a screen shows.
  void letGoPastTheWindow({
    required int bytes,
    required int step,
    required int from,
  });
}

/// The one maker of playback's pictures (the AE RAM-preview green bar
/// analogue): it walks what is WANTED ([FrameDemand]) from the playhead on
/// and composites the first picture that is not there — one at a time,
/// yielding between them. A new demand replaces the one being followed
/// (generation counter cancellation).
///
/// Under the hand that draws it stays paused until [idleDelay] has elapsed
/// since the last [notifyEditActivity], so drawing never contends with
/// warming. 🚨A run that PLAYS is followed at once (유저 2026-10-08: 「1
/// 재생누르면 바로 재생」) — ↩️it waited out the same quiet window, 1.2
/// seconds from the last stroke or seek to the first picture, and nothing
/// draws under a run.
///
/// 🚨IT RESTS WHEN NO MORE FITS (유저 2026-10-08: 「4 허용치도 해결」). A
/// picture is made only when the allowance has room for it, or can be given
/// room by letting go of pictures wanted LATER than it ([room]). When
/// neither, what is held IS the window, and the walk rests until the
/// playhead moves it on. ↩️It made every frame it was asked for and left the
/// budget to evict behind it — and whatever the budget would not evict, it
/// kept.
class PlaybackPrerenderScheduler {
  PlaybackPrerenderScheduler({
    required this.pictures,
    required this.resolveCut,
    this.room,
    this.beforeCompose,
    this.idleDelay = const Duration(milliseconds: 400),
    this.yieldsToTheEventLoop = true,
    this.onionPlacement = _onTop,
    this.stepsAhead = _asFarAsTheRoomHolds,
  });

  static OnionSkinPlacement _onTop() => OnionSkinPlacement.onTop;

  static int? _asFarAsTheRoomHolds() => null;

  /// How many steps on from the playhead the walk makes pictures — never
  /// further, whatever the room — or null, as far as the room holds. Asked
  /// as each walk starts over, as the playhead moves it on.
  ///
  /// 🗣️ONLY N SECONDS AHEAD, ALWAYS (card conte-view-playback-costs-three-
  /// times-the-cpu-on-a-1500-cut-file, Q4 = 「언제나 N초 앞까지만」, 유저
  /// 2026-12-04): what lies further is not MADE — and what is held there is
  /// let go by the room's one law, as it falls past the window
  /// ([PictureRoom.letGoPastTheWindow]), so a run the room holds whole goes
  /// round on what it holds. Every mode reads it ([PlaybackMode]): rendering
  /// first fills these steps before it goes.
  final int? Function() stepsAhead;

  /// Where the ghosts of a canvas standing on the frames warmed lie
  /// ([StandingDemand.placement]) — asked as each demand is made.
  final OnionSkinPlacement Function() onionPlacement;

  /// What a frame's picture is, where the screen looks for it — what is
  /// made, what [has] counts, and what a picture that threw is remembered by.
  final PlaybackPictures pictures;
  final Cut? Function(CutId cutId) resolveCut;

  /// Null = there is room for everything (a test that fills no budget).
  final PictureRoom? room;

  /// Fills what a frame's composite reads from OUTSIDE the cel store before
  /// the frame is composed — a movie kept as a reference is decoded here, so
  /// a warmed frame holds its picture and the green bar means what it says
  /// (「초록 바는 지금 그림에 쓰는 그 캐시와 예산이다」).
  final Future<void> Function(Cut cut, int frameIndex)? beforeCompose;

  final Duration idleDelay;

  /// How the walk lets other work in between two steps: by a turn of the
  /// event loop — a zero timer — or, false, by a microtask.
  final bool yieldsToTheEventLoop;

  final ValueNotifier<PrerenderProgress> _progress = ValueNotifier(
    PrerenderProgress.none,
  );
  ValueListenable<PrerenderProgress> get progress => _progress;

  final ValueNotifier<int> _landings = ValueNotifier<int>(0);

  /// Ticks each time a picture lands — what a view that shows playback's
  /// pictures repaints on.
  Listenable get landings => _landings;

  final ValueNotifier<int> _changes = ValueNotifier<int>(0);

  /// Ticks whenever the answer a run that WAITS is waiting for may have
  /// changed: a picture landed, a picture was given up on, or the walk came
  /// to rest ([isResting]). ↩️A waiting run looked again on [landings] and
  /// on [progress] — and progress is a value: a walk that rests on the same
  /// count twice changes nothing and tells nobody, which is a run put on a
  /// frame of a film that is all made.
  Listenable get changes => _changes;

  /// Whether the walk rests: everything wanted is there, or no more fits
  /// and what is held is the window. False from the moment it is woken —
  /// it has not looked yet.
  bool get isResting => _resting != null;

  FrameDemand? _demand;

  /// What is being followed — the order the budget lets go against.
  FrameDemand? get demand => _demand;

  /// How long making a picture has been taking: a running mean over the
  /// pictures that landed, zero before the first.
  Duration get composeTime => _composeTime;
  Duration _composeTime = Duration.zero;

  int _generation = 0;
  DateTime _lastActivity = DateTime.fromMillisecondsSinceEpoch(0);
  bool _disposed = false;

  /// Pending while a walk has something to do; null while it rests or
  /// nothing is followed.
  Completer<void>? _busy;

  /// Completes when the walk rests — everything wanted is there, or no
  /// more fits — or is cancelled (test hook).
  Future<void> get idle => _busy?.future ?? Future<void>.value();

  void _settle() {
    final busy = _busy;
    _busy = null;
    busy?.complete();
  }

  /// Whether every one of [shown] is there to show — or can never be: a
  /// picture whose making throws is not waited for.
  bool has(List<DemandedPicture> shown) => _firstMissing(shown) == null;

  /// ⛔A picture that already threw at this exact content is not missing:
  /// nothing about it changed, and the open blocks — so it is not paid for
  /// again ([PictureState.gaveUp]).
  DemandedPicture? _firstMissing(List<DemandedPicture> shown) {
    for (final picture in shown) {
      if (pictures.standingOf(picture).state == PictureState.toCome) {
        return picture;
      }
    }
    return null;
  }

  /// Warms one cut, playhead-outward from [aroundFrameIndex] — and then,
  /// when [followedByCutId] names a next cut, that cut start-to-end
  /// ([StandingDemand], where the order and its reasons are).
  void requestWarmCut({
    required CutId cutId,
    int aroundFrameIndex = 0,
    CutId? followedByCutId,
  }) {
    final cut = resolveCut(cutId);
    if (cut == null) {
      return;
    }
    final next = followedByCutId == null
        ? null
        : resolveCut(followedByCutId);
    follow(
      StandingDemand(
        cutId: cutId,
        // ⑯ / B1: the SHARED law ([cutWarmFrameCount]) — the warm reaches
        // what was AUTHORED, not just the conte length, and the runway
        // past the cut end takes drawings like any other frame.
        frameCount: cutWarmFrameCount(cut),
        around: aroundFrameIndex,
        nextCutId: next == null ? null : followedByCutId,
        nextFrameCount: next == null ? 0 : cutWarmFrameCount(next),
        resolveCut: resolveCut,
        placement: onionPlacement(),
      ),
    );
  }

  /// Follows [demand] from here on, in place of whatever was followed.
  void follow(FrameDemand demand) {
    final generation = ++_generation;
    _demand = demand;
    _startOver = false;
    _progress.value = PrerenderProgress(
      cached: 0,
      total: _walkedOf(demand.length),
    );
    _busy ??= Completer<void>();
    _flushPendingWaits();
    wake();
    unawaited(_run(generation, demand));
  }

  /// Restarts the idle debounce; warming stays paused while edits are hot.
  void notifyEditActivity() {
    _lastActivity = DateTime.now();
  }

  /// When the last edit was told of ([notifyEditActivity]).
  @visibleForTesting
  DateTime get lastEditActivity => _lastActivity;

  /// Open input holds (pen down, drag in flight). While any hold is open
  /// warming stands down HARD: the idle gate stays closed regardless of
  /// elapsed time, and a frame ahead whose lay is not made yet leaves the
  /// line (`shouldAbort`, read before a frame is made and as the quiet
  /// turn's and the store's `gone`) — a live stroke never shares the
  /// UI/raster threads with opportunistic cache warming (R13-3: the
  /// commit-timing stutter). A lay on its way goes to the engine a part at a
  /// time and leaves between two of them (`EngineStackScreen.composeByParts`,
  /// 2026-12-29 — ↩️one composite, one submission, run to its end: H59 B2,
  /// 11-17); the part handed runs to its own.
  int _inputHolds = 0;

  /// Whether any hold is open ([beginInputHold]) — what a bar that counts
  /// the frames ready waits behind while the hand moves what they are made
  /// of ([PlaybackCacheBudget.playbackReadyRunsForCut], F-620-Q3).
  ValueListenable<bool> get handOn => _handOn;
  final ValueNotifier<bool> _handOn = ValueNotifier<bool>(false);

  void beginInputHold() {
    _inputHolds += 1;
    _tellTheHand();
  }

  void endInputHold() {
    if (_inputHolds > 0) {
      _inputHolds -= 1;
    }
    _tellTheHand();
    // The release opens a fresh quiet window: warming resumes idleDelay
    // after the pen lifts, not the instant it lifts.
    notifyEditActivity();
    if (_inputHolds == 0) {
      _holdsClosed();
    }
  }

  /// [handOn] as the holds stand — told nobody once disposed: a press a
  /// project closed under lets go of its warmer after (`WarmerHand`).
  void _tellTheHand() {
    if (!_disposed) {
      _handOn.value = _inputHolds > 0;
    }
  }

  /// Open reads of the engine that wait for the GPU ([beginEngineRead]).
  int _engineReads = 0;

  /// A read of the engine that waits for the GPU begins: a save pressing
  /// the cels it takes from RAM (`ProjectFileDoor._saveArchive`, its
  /// `SaveStretch.pressing`). Warming stands down under it as under a hold
  /// ([beginInputHold]): the GPU runs what it is handed in turn, so a
  /// picture handed between two of the read's batches is one the next
  /// batch waits behind — the UI thread with it. ⚠️No hand: [handOn] stays
  /// as the hand has it, and its end opens no quiet window — no edit came.
  ///
  /// 🔬A stroke across one cel of 3896×2748 (683 tiles) and a save at once,
  /// CSM 14, warming free to walk (Surface Pro 11, `flutter test`, card
  /// keep-every-save-light-and-every-file-small, 2026-12-13): a batch of
  /// 64 tiles read off the engine 1–78 ms, the same batch read again at
  /// once ~1 ms — behind it, a picture of 25,280 workgroups handed between
  /// the two; the save 0.45–1.25 s, the UI thread held up to 108 ms. The
  /// walk held while it pressed: each batch 1–3 ms, the save 119–224 ms,
  /// the longest hold-up 5–33 ms.
  void beginEngineRead() {
    _engineReads += 1;
  }

  void endEngineRead() {
    if (_engineReads > 0) {
      _engineReads -= 1;
    }
    if (_engineReads == 0) {
      _holdsClosed();
    }
  }

  /// How many reads of the engine are open ([beginEngineRead]) — a probe.
  @visibleForTesting
  int get engineReadsOpen => _engineReads;

  /// Whether warming stands down for a hold or a read whatever the quiet
  /// window says ([beginInputHold], [beginEngineRead]).
  bool get _heldDown => _inputHolds > 0 || _engineReads > 0;

  /// Completes once the last open hold closes — or [cancel], [follow] or
  /// [dispose] flushes the waits ([_flushPendingWaits]). No timer, as a
  /// rest has none ([_resting]): a hold lasts as long as the hand does.
  Completer<void>? _holdsClose;

  Future<void> _untilHoldsClose() =>
      (_holdsClose ??= Completer<void>()).future;

  void _holdsClosed() {
    final close = _holdsClose;
    _holdsClose = null;
    close?.complete();
  }

  /// True when warming may touch the UI thread and the GPU right now.
  bool _isQuietNow() =>
      !_heldDown && DateTime.now().difference(_lastActivity) >= idleDelay;

  /// Completes once no hold is open and [idleDelay] has passed since the
  /// last edit — the gate warming stands behind, for any other render that
  /// draws nothing the hand waits for to stand behind too (the panels'
  /// pictures, F-533).
  ///
  /// 🔬A panel's picture that did not wait (11-05, S5_BA cut 352 with the
  /// storyboard tab open): every row composed at canvas resolution after
  /// each stroke, through the strokes after it — the Surface Pro 11's ink
  /// p50 7.5 → 187–204 ms from the second stroke, its GPU memory swinging
  /// a gigabyte; the main PC dropped a stroke's frames 1,006 → 92.
  Future<void> untilQuiet() => _untilQuiet(() => _disposed);

  /// Completes once no hold is open — at once where none is — or the
  /// scheduler goes: the hand off the glass, not the quiet after it
  /// ([untilQuiet]). What a picture that is no warming stands behind: a big
  /// row's (`PanelPictures.cel`), made as the pen lifts.
  Future<void> untilHandUp() async {
    while (!_disposed && _inputHolds > 0) {
      await _untilHoldsClose();
    }
  }

  /// Outstanding gate/yield waits, cancellable as a group: [cancel],
  /// [follow] and [dispose] flush them so a parked walk resumes at once,
  /// sees its stale generation and exits — no timer outlives the scheduler
  /// (widget tests assert exactly that at teardown).
  final Map<Timer, Completer<void>> _pendingWaits = {};

  Future<void> _wait(Duration duration) {
    final completer = Completer<void>();
    late final Timer timer;
    timer = Timer(duration, () {
      _pendingWaits.remove(timer);
      completer.complete();
    });
    _pendingWaits[timer] = completer;
    return completer.future;
  }

  /// The walk's step aside between two of its steps ([yieldsToTheEventLoop]).
  Future<void> _yield() => yieldsToTheEventLoop
      ? _wait(Duration.zero)
      : Future<void>.microtask(() {});

  void _flushPendingWaits() {
    final waits = Map.of(_pendingWaits);
    _pendingWaits.clear();
    for (final entry in waits.entries) {
      entry.key.cancel();
      entry.value.complete();
    }
    _holdsClosed();
  }

  /// A walk that rests — it has nothing to make, or no room to make it in —
  /// waits here for something to change. No timer: a rest can last as long
  /// as the playhead stands.
  Completer<void>? _resting;

  bool _startOver = false;

  /// Something the walk rests on has moved — the playhead, a picture let
  /// go, the room there is — so it looks again. [fromTheStart] when what it
  /// had walked over may no longer be there: the pictures themselves
  /// changed under it.
  void wake({bool fromTheStart = false}) {
    if (fromTheStart) {
      _startOver = true;
    }
    final resting = _resting;
    if (resting == null) {
      return;
    }
    _resting = null;
    // Busy from here, not from when the walk next runs: [idle] asked right
    // after a wake waits for the walk it woke.
    _busy ??= Completer<void>();
    resting.complete();
  }

  Future<void> _rest(int generation) {
    if (_isStale(generation)) {
      return Future<void>.value();
    }
    pictures.rest();
    _settle();
    final resting = _resting = Completer<void>();
    // Told once it rests in every sense: whoever hears it may wake it.
    _changes.value += 1;
    return resting.future;
  }

  void cancel() {
    _generation += 1;
    _demand = null;
    _progress.value = PrerenderProgress.none;
    _flushPendingWaits();
    wake();
    _settle();
  }

  void dispose() {
    _disposed = true;
    _generation += 1;
    _demand = null;
    _flushPendingWaits();
    wake();
    _settle();
    _progress.dispose();
    _landings.dispose();
    _changes.dispose();
    _handOn.dispose();
  }

  /// How many steps of a demand [length] long the walk makes from [lead]
  /// on: as far as the run wants and no further than [stepsAhead] from the
  /// playhead — but the step the walk starts on, whatever: a run that waits
  /// for its picture waits for that one.
  int _walkedOf(int length, {int lead = 0}) {
    final reach = stepsAhead();
    return reach == null
        ? length
        : math.min(length, math.max(1, reach - lead));
  }

  Future<void> _run(int generation, FrameDemand demand) async {
    // How many frames, on from where the walk starts, are there.
    var reached = 0;
    // What the pictures of those frames weigh, each part once: what a
    // window that is still filling is measured by.
    var walkedBytes = 0;
    final weighed = <Object>{};
    var startedAhead = 0;
    final askedAhead = _AskedAhead(this, generation, demand);
    while (true) {
      if (demand.yieldsToEditing) {
        await _idleGate(generation);
      }
      if (_isStale(generation)) {
        return;
      }
      final length = demand.length;
      if (length <= 0) {
        _progress.value = PrerenderProgress.none;
        await _rest(generation);
        continue;
      }
      // Where the walk starts: the playhead, or — where the clock will not
      // wait — as far ahead of it as a picture takes to make.
      final ahead = demand.leadFor(_composeTime);
      final lead = math.min(ahead ?? 0, length - 1);
      final walked = _walkedOf(length, lead: lead);
      List<DemandedPicture>? at(int index) =>
          index < walked ? demand.picturesAt((lead + index) % length) : null;
      final pass = (at: at, stepAt: (int index) => (lead + index) % length);

      final moved = demand.advanced();
      if (moved > 0 && reached > 0) {
        final left = math.max(0, reached - moved);
        walkedBytes = walkedBytes * left ~/ reached;
        reached = left;
      }
      // The frame the walk starts on is asked again every time: it is the
      // one about to be shown, and a picture let go from under it (memory
      // pressure, a borrowed line) must not be taken as still there. A walk
      // that starts somewhere else has walked over other frames.
      if (_startOver ||
          lead != startedAhead ||
          (reached > 0 && !has(at(0) ?? const []))) {
        _startOver = false;
        startedAhead = lead;
        reached = 0;
      }
      if (reached == 0) {
        walkedBytes = 0;
        weighed.clear();
      }

      // A step that is already there costs a lookup, one read for the first
      // time a frame's reading: passed over a turn's work at a time.
      // ↩️Thirty-two steps at a time, whatever they cost.
      DemandedPicture? missing;
      var ended = false;
      final turn = TurnOfWork();
      do {
        final shown = at(reached);
        if (shown == null) {
          ended = true;
          break;
        }
        missing = _firstMissing(shown);
        if (missing != null) {
          break;
        }
        if (shown.isNotEmpty) {
          walkedBytes += pictures.weighNew(shown.first, weighed);
        }
        reached += 1;
      } while (!turn.isSpent);
      if (missing == null && !ended) {
        // A turn's worth walked over: let interactive work in, walk on.
        await _yield();
        continue;
      }
      if (missing == null) {
        // Everything wanted is there.
        _progress.value = PrerenderProgress(cached: reached, total: reached);
        await _rest(generation);
        continue;
      }
      // Asked for ahead and still being made: the walk waits for it — its
      // room was made then, and its landing is told where it lands — and
      // keeps asking past it, so as many stay on their way.
      final waitingFor = (missing.cut.id, missing.frameIndex);
      final asked = askedAhead.landingOf(waitingFor);
      if (asked != null) {
        _progress.value = PrerenderProgress(
          cached: reached,
          total: _expected(walked, reached: reached, walkedBytes: walkedBytes),
        );
        askedAhead.askPast(pass, from: reached + 1, waitingFor: waitingFor);
        await asked;
        if (_isStale(generation)) {
          return;
        }
        await _yield();
        continue;
      }
      // 🚨THE ROOM IS ASKED FOR WHAT THE PICTURE WILL BE MADE AS (card
      // playback-picture-weight-estimates): what its making reads first is
      // read first, and each row is weighed by the plan its image is made
      // by. 🔬Weighed as the canvas a row, a cut's head asked 1.5–2× what it
      // weighs and one inked onto the pasteboard less (10-15, PC, a copy of
      // the user's project, full level: 29.5MB asked for 15.9, 29.5 for
      // 47.0) — and a room asked for more than it needs lets go of more.
      // 🚨ONE FRAME'S FAILURE IS ONE FRAME'S here too ([_compose]): what
      // its making reads first, and its weighing, read its cels' tiles —
      // a shell's whose slot the engine let go reads its cel's kept bytes,
      // which may not read this moment. ↩️Unguarded till 12-18, a throw
      // here ended the walk unheard (검증/서피스 12-18 16:24, the run's
      // room held: 「처리 안 된 예외」 from `EngineStackScreen.bytesToMake`).
      final int pictureBytes;
      final Duration filled;
      try {
        // Filled first, as its making would be ([_compose]): a movie's
        // picture not decoded yet weighs as the canvas.
        final filling = Stopwatch()..start();
        await beforeCompose?.call(missing.cut, missing.frameIndex);
        filled = filling.elapsed;
        if (_isStale(generation)) {
          return;
        }
        await pictures.readIn(missing);
        if (_isStale(generation)) {
          return;
        }
        pictureBytes = await pictures.bytesToMake(missing);
      } on Object catch (error, stack) {
        _gaveUpOn(missing, error, stack);
        _changes.value += 1;
        await _yield();
        continue;
      }
      if (_isStale(generation)) {
        return;
      }
      final step = (lead + reached) % length;
      // 🗣️WHAT LIES PAST THE WINDOW IS LET GO AS IT FALLS PAST IT, THE ROOM
      // LEFT OR NOT (card cut-346-plays-with-frames-missing-on-the-galaxy-
      // tab, Q4 = drop, 유저 2026-11-26: 「근데 지금대로로 하면 소재가
      // 실시간재생만큼 안따라와서 버벅인다고 하는건데 이걸이해못해?
      // 버벅이는데 앞에 초록띠인구간이 있는게 의문이란거야. 버벅이지 않으면
      // 말도안해」 · 「말한대로도 하자. 초록띠 앞에 남는건 사용자입장에서도
      // 의문일거야. 나랑 같은생각 하는사람 많을테니」). Where the room holds
      // less than every step, the pictures past what it holds go before the
      // walk makes its next — by the one order, a second time to let go
      // beside the room running out. ↩️They went only as the room ran out:
      // a lap's pictures stood green ahead of a run that waited for every
      // picture it showed (🔬main PC, 11-26, a copy of the user's cut 346
      // under the Galaxy Tab's 2040 MB: at most 32 of its 83 held, the
      // lap before's among them, while the playhead went as fast as the
      // walk made pictures).
      final madeRoom = await _madeRoom(
        generation,
        demand,
        (bytes: pictureBytes, step: step, from: lead),
      );
      if (_isStale(generation)) {
        return;
      }
      if (madeRoom == null) {
        continue; // A hand came down: the gate, and the walk from there.
      }
      // 🚨WHAT A RUN WAITS FOR IS MADE WHATEVER THE ROOM: an allowance with
      // no room for it — every picture held is on a screen — would stand
      // that run for good. Where the clock waits, the run stands BEFORE a
      // frame that is not there (`playheadWay`, 유저 2026-10-15 F-365-Q1): it
      // waits for the frame after the one under the playhead, or for that
      // one while it is not there (a run put on it). Where the clock does
      // not wait, the picture the walk starts on is the one a screen is
      // about to show. The media viewer's walk asks for the page after the
      // one on screen whatever the room for the same reason
      // (`_ReadAhead.walk`).
      // ↩️Only the picture the walk starts on was: under the playhead, which
      // a run standing before the next frame already shows — and a picture
      // bigger than half the room never got room beside it while the run
      // waited for it for good (🔬10-15: cut 4's head weighs 47MB, under a
      // 64MB line). Before that it was the picture under the playhead alone,
      // which a walk that starts ahead of it never made: under a line that
      // small a run that skips showed nothing new at all (F-365).
      if (!madeRoom && reached > (ahead == null ? 1 : 0)) {
        // No more fits: what is held is the window.
        _progress.value = PrerenderProgress(cached: reached, total: reached);
        await _rest(generation);
        continue;
      }
      _progress.value = PrerenderProgress(
        cached: reached,
        total: _expected(walked, reached: reached, walkedBytes: walkedBytes),
      );
      final making = pictures.partsToMake(missing);
      final landing = _compose(generation, demand, missing, filled: filled);
      askedAhead.askPast(
        pass,
        from: reached + 1,
        making: (bytes: pictureBytes, parts: making),
      );
      final landed = await landing;
      askedAhead.madeItsOwn();
      if (_isStale(generation)) {
        return;
      }
      if (!landed) {
        // Interrupted — the frame waits behind the idle gate and is made
        // when quiet returns — or it threw, and the record passes it. The
        // yield keeps a compose that keeps coming back empty from spinning.
        // A picture that threw will not come: a run waiting for it goes on.
        _changes.value += 1;
        await _yield();
        continue;
      }
      _landed(step);
      _changes.value += 1;
      // Yield so interactive work interleaves between pictures.
      await _yield();
    }
  }

  /// Whether the [room] has made room for [picture] — what lies past the
  /// window it holds let go first ([PictureRoom.letGoPastTheWindow]) — or
  /// null where the walk went stale, or a hand it stands aside for came
  /// down, before what the room is asked by was read.
  ///
  /// 🚨WHAT IT IS ASKED BY IS READ OVER TURNS BEFORE EACH PICTURE THAT FINDS
  /// IT UNREAD ([PictureRoom.isReadAhead]; card a-long-films-conte-play-
  /// stands-still-as-the-window-is-let-go-past, 2026-12-24): the lighter a
  /// picture, the further the window it is weighed in reaches. ↩️It was read
  /// once a walk, as far as the first picture's weight had it — and a
  /// lighter one's window read the rest in the turn that let go past it:
  /// 🔬the conte of a 1500-cut file played from its head stood still up to
  /// 2.66 s, the thread held 2.1 s at a time (검증/서피스, release).
  Future<bool?> _madeRoom(
    int generation,
    FrameDemand demand,
    ({int bytes, int step, int from}) picture,
  ) async {
    final room = this.room;
    if (room == null) {
      return true;
    }
    final (:bytes, :step, :from) = picture;
    bool ask() {
      room.letGoPastTheWindow(bytes: bytes, step: step, from: from);
      return room.makeRoomFor(bytes: bytes, step: step);
    }

    final asked = pictures.walkingOnce(
      () => room.isReadAhead(bytes: bytes, from: from) ? ask() : null,
    );
    if (asked != null) {
      return asked;
    }
    final read = await room.readAhead(
      bytes: bytes,
      from: from,
      aside: () async {
        await _yield();
        return !_isStale(generation) &&
            (!demand.yieldsToEditing || _isQuietNow());
      },
    );
    return read && !_isStale(generation) ? pictures.walkingOnce(ask) : null;
  }

  /// [picture] given up on, as [error] threw making it: noted, so the walk
  /// passes it at the content it has now, and reported.
  ///
  /// Skipping the frame is right; hiding WHY is not. The failure reaches
  /// the framework's error channel rather than vanishing, so a permanently
  /// unreachable cel is diagnosable instead of showing up only as a walk
  /// that never finishes. The record is what keeps that report to once per
  /// content state instead of once per stroke.
  void _gaveUpOn(DemandedPicture picture, Object error, StackTrace stack) {
    pictures.noteFailure(picture, error: error);
    reportPictureFailure(
      (error, stack),
      library: 'playback prerender',
      doing:
          'warming cut ${picture.cut.id.value} frame ${picture.frameIndex}',
      of: (cut: picture.cut, frameIndex: picture.frameIndex),
    );
  }

  /// How many frames the walk expects to get there: all [length] of them,
  /// or — going by what the ones walked so far weigh — as many as the room
  /// holds.
  int _expected(int length, {required int reached, required int walkedBytes}) {
    final allowed = room?.bytes;
    if (allowed == null || walkedBytes <= 0 || reached <= 0) {
      return length;
    }
    final fitting = (reached * allowed) ~/ walkedBytes;
    return math.min(length, math.max(fitting, reached + 1));
  }

  /// Makes [picture]; true when it landed. False when it was interrupted
  /// or threw. What its composite reads from outside the cel store is filled
  /// first ([beforeCompose]) — where the walk filled it before it weighed
  /// the picture, what that took is [filled], of the making's own time.
  Future<bool> _compose(
    int generation,
    FrameDemand demand,
    DemandedPicture picture, {
    Duration? filled,
  }) async {
    final cut = picture.cut;
    final frameIndex = picture.frameIndex;
    final watch = Stopwatch()..start();
    // 🚨ONE FRAME'S FAILURE IS ONE FRAME'S. A picture reads cel STORAGE, so
    // a cel whose bytes are unreachable throws from in here — and this
    // future is nobody's to await, so a throw used to abandon the whole
    // walk: progress froze where it stopped and every later frame was never
    // warmed. Give up on the frame, keep the walk.
    final bool landed;
    try {
      if (filled == null) {
        await beforeCompose?.call(cut, frameIndex);
        if (_isStale(generation)) {
          return false;
        }
      }
      landed = await pictures.make(
        picture,
        shouldAbort: () =>
            _isStale(generation) ||
            (demand.yieldsToEditing && !_isQuietNow()),
        due: () => _shownNextIsMissing(demand),
      );
    } on Object catch (error, stack) {
      _gaveUpOn(picture, error, stack);
      return false;
    }
    if (brushLabProfile) {
      // ignore: avoid_print — BRUSH_LAB_PROFILE-armed builds only.
      print(
        '[lab-warm] f=$frameIndex ${watch.elapsedMilliseconds}ms'
        '${landed ? '' : ' INTERRUPTED'}',
      );
    }
    if (!landed) {
      return false;
    }
    final took = watch.elapsed + (filled ?? Duration.zero);
    WarmSteps.made(took.inMicroseconds);
    PlayheadTrace.landed(cut: cut.id.value, frame: frameIndex);
    _composeTime = _composeTime == Duration.zero
        ? took
        : (_composeTime * 3 + took) ~/ 4;
    return true;
  }

  /// A picture made for [step] has landed: the room is asked again, by what
  /// it does weigh, and whoever counts landings hears of it.
  ///
  /// 🚨WHAT THE WALK MADE, THE BUDGET KEEPS (F-365, 유저 2026-10-15 · iPad
  /// · AMMI OP: 「재생전 렌더링은 3번컷 처음부분에서 막혀서 그이후로
  /// 재생해도 재생안되고」). The room was made by what the picture was
  /// weighed as before it was made — a row whose cel was not read yet, as
  /// the canvas ([PlaybackPictures.bytesToMake]) — and a row inked out onto
  /// the pasteboard weighs more. Asked again, the room lets go, as it did
  /// before the picture was made, only of pictures wanted after it: the line is
  /// overrun by what the estimates missed, no more, and the walk's next ask
  /// finds no room and rests. ↩️A trim of everything but the frame under
  /// the playhead ran here, and the picture just made — the one wanted
  /// latest — was what it let go of: the walk found it missing, made it
  /// again, and never rested; a run that renders first waits for the walk
  /// to rest.
  ///
  /// ★The law the export held its rows by (`HeldRows`, until 7′): by what a
  /// row does weigh, never letting go of one shown sooner. ⛔Not the media viewer's
  /// `keeping` — the page that landed and nothing else: its room is asked by
  /// the very size that lands. Here, keeping only what landed would let go
  /// of the picture before it, and the walk would make the two in turn.
  void _landed(int step) {
    room?.makeRoomFor(bytes: 0, step: step);
    _landings.value += 1;
  }

  bool _isStale(int generation) => _disposed || generation != _generation;

  /// 🚨WHAT A RUN SHOWS NEXT IS NOT BACKGROUND WORK ([PlaybackPictures.make]):
  /// while the frame under the playhead or the one after it has no picture,
  /// nothing the walk makes waits for a quiet between the run's held frames
  /// — the next held frame shows it, and the quiet that frame leaves comes
  /// after it. A walk that keeps ahead of the playhead makes in the quiets.
  bool _shownNextIsMissing(FrameDemand demand) =>
      !has(demand.picturesAt(0) ?? const []) ||
      !has(demand.picturesAt(1) ?? const []);

  Future<void> _idleGate(int generation) =>
      _untilQuiet(() => _isStale(generation));

  Future<void> _untilQuiet(bool Function() givenUp) async {
    while (!givenUp()) {
      if (_isQuietNow()) {
        return;
      }
      // With a hold or a read open, until it closes; else the rest of the
      // window since the last edit, asked again where an edit came
      // meanwhile.
      // ↩️A hold was polled on a 50ms heartbeat, and a widget test that
      // holds the warmer to its end — so what a file decodes is the
      // test's own asking — left that timer pending once the tree was
      // gone: every one stopped the warmer by hand (card a-test-lending-
      // the-real-clock-leaves-the-warmer-running, 11-16).
      if (_heldDown) {
        await _untilHoldsClose();
        continue;
      }
      await _wait(idleDelay - DateTime.now().difference(_lastActivity));
    }
  }
}

/// Where one pass of a walk stands: the pictures each index on from its
/// start shows ([at]), and the step that index is ([stepAt]).
typedef _Pass = ({
  List<DemandedPicture>? Function(int index) at,
  int Function(int index) stepAt,
});

/// 🚨WHAT THE WALK WANTS NEXT IS ASKED FOR BEFORE IT WAITS. A picture
/// waits for its raster to come back; the next missing pictures' rasters
/// queue behind it meanwhile. Measured 10-10 (camera view, profile, two
/// rounds): the whole cut made 7–30% sooner.
///
/// One per walk ([PlaybackPrerenderScheduler]'s): the pictures it asked for
/// ahead while they are on their way, by cut and frame ([_OnItsWay]).
final class _AskedAhead {
  _AskedAhead(this._scheduler, this._generation, this._demand);

  /// How many missing pictures past the one it waits for a walk asks for
  /// before it waits.
  static const int _most = 2;

  /// How many steps past where it stands it looks for them.
  static const int _furthest = 32;

  final PlaybackPrerenderScheduler _scheduler;
  final int _generation;
  final FrameDemand _demand;
  final _onTheirWay = <(CutId, int), _OnItsWay>{};

  /// What the walk makes itself, while it is being made ([askPast]'s
  /// `making`, till [madeItsOwn]): not in the cache yet, so a picture
  /// ahead asks room for it as well.
  ({int bytes, Set<Object> parts})? _walksOwn;

  /// The walk's own picture has landed, or will not ([_walksOwn]).
  void madeItsOwn() => _walksOwn = null;

  /// The bytes of what is being made and not in the cache yet: the walk's
  /// own, and each picture ahead whose room is made.
  int _beingMade() => _onTheirWay.values.fold(
    _walksOwn?.bytes ?? 0,
    (bytes, asked) => bytes + asked.bytes,
  );

  /// The landing of the picture at [picture] — cut and frame — while it is
  /// on its way.
  Future<bool>? landingOf((CutId, int) picture) =>
      _onTheirWay[picture]?.landing;

  /// Asks for the missing pictures past [from], in the pass's order, until
  /// [_most] are on their way — none while the pictures have no room for
  /// what another reads to be drawn ([PlaybackPictures.roomToAskAhead]).
  /// [making] is what the walk makes itself;
  /// [waitingFor], one asked ahead that the walk waits for now — its own
  /// now, not one ahead of it.
  ///
  /// Each is the walk's own compose — what a frame reads from outside the
  /// cel store is filled first, a failure is said once — with its room made
  /// first, as the walk makes room: room for everything still being made as
  /// well, since a picture being made is not in the cache yet, and a room
  /// that counted only the cache held a third picture where two fit. A
  /// frame whose parts are all being made already comes with them and is
  /// not asked for: a held drawing shown on the next frames would take every
  /// place ahead. Its landing is told when it lands, as the walk tells its
  /// own: a run waiting for that frame learns it then, not when the walk
  /// gets there.
  ///
  /// 🚨ON ITS WAY FROM THE ASK, ITS ROOM MADE ONCE IT IS WEIGHED (F-610,
  /// 2026-11-19): a picture is weighed on the engine's thread, behind the
  /// pictures asked for before it ([PlaybackPictures.bytesToMake]) — so
  /// each asked for here takes its place at once, as one being made does,
  /// and asks its room when its weight is told ([_weighedThenMade]). One
  /// with no room then is not made, nor any asked for after it in the same
  /// ask: the walk gets to it and says what is held is the window. ↩️Its
  /// room was made here, before it took its place, by a weight counted on
  /// this isolate: every tile its plan lays on, several times what it
  /// comes to weigh.
  void askPast(
    _Pass pass, {
    required int from,
    ({int bytes, Set<Object> parts})? making,
    (CutId, int)? waitingFor,
  }) {
    final scheduler = _scheduler;
    if (making != null) {
      _walksOwn = making;
    }
    int ahead() =>
        _onTheirWay.length - (_onTheirWay.containsKey(waitingFor) ? 1 : 0);
    final spoken = {
      ...?_walksOwn?.parts,
      for (final asked in _onTheirWay.values) ...asked.parts,
    };
    final asking = _Asking();
    for (var look = from;
        ahead() < _most &&
            scheduler.pictures.roomToAskAhead &&
            look < from + _furthest;
        look += 1) {
      final shown = pass.at(look);
      if (shown == null) {
        return;
      }
      final picture = scheduler._firstMissing(shown);
      if (picture == null) {
        continue;
      }
      final key = (picture.cut.id, picture.frameIndex);
      final parts = scheduler.pictures.partsToMake(picture);
      if (_onTheirWay.containsKey(key) || spoken.containsAll(parts)) {
        continue;
      }
      spoken.addAll(parts);
      final asked = _onTheirWay[key] = _OnItsWay(
        picture,
        parts,
        step: pass.stepAt(look),
      );
      asked.landing = _weighedThenMade(asked, asking);
    }
  }

  /// The picture [asked] for ahead weighed, its room made and then made
  /// ([askPast]): true when it landed — false with no room for it, or for
  /// one of its ask ([asking]) before it, and as the walk's own compose
  /// says.
  Future<bool> _weighedThenMade(_OnItsWay asked, _Asking asking) async {
    final scheduler = _scheduler;
    final _OnItsWay(:picture, :step) = asked;
    final key = (picture.cut.id, picture.frameIndex);
    // ⚠️Weighed by what is in hand, without reading first as the walk's
    // own is: an ask ahead is made so as not to wait. A row whose cel is
    // not read yet is weighed as the canvas, and the room is asked again
    // by what it lands as ([PlaybackPrerenderScheduler._landed]).
    final int bytes;
    try {
      bytes = await scheduler.pictures.bytesToMake(picture);
    } on Object {
      // What will not be weighed is said where the walk gets to it, and
      // weighs it itself: here it is a picture not asked for.
      _onTheirWay.remove(key);
      return false;
    }
    final room = scheduler.room;
    if (scheduler._isStale(_generation) ||
        asking.full ||
        !(room?.makeRoomFor(bytes: _beingMade() + bytes, step: step) ??
            true)) {
      asking.full = true;
      _onTheirWay.remove(key);
      return false;
    }
    asked.bytes = bytes;
    final landed = await scheduler._compose(_generation, _demand, picture);
    _onTheirWay.remove(key);
    if (!scheduler._isStale(_generation)) {
      if (landed) {
        scheduler._landed(step);
      }
      scheduler._changes.value += 1;
    }
    return landed;
  }
}

/// A picture asked for ahead, on its way ([_AskedAhead]): the picture, the
/// parts it makes and the step it is wanted at, what it was weighed as once
/// its room is made — none till then, nothing of it is being made —, and
/// its landing.
final class _OnItsWay {
  _OnItsWay(this.picture, this.parts, {required this.step});

  final DemandedPicture picture;
  final Set<Object> parts;
  final int step;
  int bytes = 0;
  late final Future<bool> landing;
}

/// One ask ahead ([_AskedAhead.askPast]): whether one of its pictures
/// found no room — none asked for after it in it is made.
final class _Asking {
  bool full = false;
}
