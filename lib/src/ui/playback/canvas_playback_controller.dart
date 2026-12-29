import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../../models/cut_id.dart';
import '../../models/held_blocks.dart' show FrameSpan;
import '../../models/project.dart';
import '../../models/project_frame_rate.dart';
import '../../models/track_id.dart';
import '../../services/playback/behind_its_clock.dart';
import '../../services/playback/playback_frame_mapping.dart';
import '../../services/playback/playback_lap.dart';
import '../../services/playback/playback_scope.dart';
import '../../services/playback/playhead_way.dart';
import '../../services/playback/playhead_way_count.dart';
import '../../services/playback/shown_pace.dart';
import '../../models/storyboard_timeline_layout.dart';
import 'playback_transport.dart';
import 'looking_ticker.dart';
import '../debug/playhead_trace.dart';
import '../present_pacing.dart';

export '../../services/playback/playback_scope.dart' show PlaybackScope;

enum PlaybackLoopMode { loop, once }

/// What a run's clock says when it is looked at.
///
/// [globalFrame] is the playlist frame the run is on by that clock;
/// [ended], that the clock has run past the run's end — which ends a run
/// that plays once, and is the lap wrapping for one that loops.
///
/// Both clocks say it. The device's is the audio-master clock (audio
/// program wiring): its frame is the one containing what is being HEARD
/// right now, and the device transport produces it. The wall clock's is
/// the controller's own, read when no device carries the run.
class ClockReading {
  const ClockReading({required this.globalFrame, this.ended = false});

  final int globalFrame;
  final bool ended;
}

/// A run: the cuts it shows, the stretch of its track it plays
/// ([PlaybackWindow]), the frames of it its clock goes round
/// ([PlaybackLap]) and how many of them are the film's — past those the
/// track lies bare ([CanvasPlaybackController.roll]) — one record, so a run
/// never has the one without the others.
typedef _Run = ({
  List<StoryboardTimelineLayoutEntry> playlist,
  PlaybackWindow window,
  PlaybackLap lap,
  int filmFrames,
});

/// Real-time canvas playback state machine.
///
/// Frame indexes derive from the ticker's wall-clock elapsed time, so when
/// the app's own frames fall behind, playback frames are skipped rather than
/// time stretched (Premiere/AE behavior). Notifies only when the resolved
/// frame actually changes; the heavyweight session playhead syncs once via
/// [onStopped].
///
/// A frame whose PICTURE is not made yet is another matter, and the owner's
/// to say ([waitsOn]): the clock stands before it until it is.
class CanvasPlaybackController extends ChangeNotifier
    implements PlaybackTransport {
  CanvasPlaybackController({
    required this.resolveProject,
    required this.resolveActiveCutId,
    required this.resolveActiveTrackId,
    required this.resolveFrameRate,
    this.onStopped,
    this.onStoppedInGap,
    this.onPlaylistWarmRequested,
    ShownPace? shownPace,
  }) : _way = PlayheadWayCount(pace: shownPace);

  final Project Function() resolveProject;

  /// Null = the session stands in a gap (no active cut, UI-R9 #3): an
  /// active-cut-scoped [play] resolves an empty playlist and no-ops.
  final CutId? Function() resolveActiveCutId;
  final TrackId Function() resolveActiveTrackId;
  final ProjectFrameRate Function() resolveFrameRate;

  /// Fired on [stop] with the last position so the owner can sync the real
  /// playhead (and switch the active cut after a play-all run).
  final void Function(PlaybackPosition lastPosition)? onStopped;

  /// Fired on [stop] when the last frame was a playlist GAP (no position):
  /// the owner parks the editing playhead there with NO active cut
  /// (UI-R9 #3 — stopping in a gap matches the editing gap semantics), and
  /// whether the run stood past the film's end ([isPastTheFilm]).
  final void Function(int globalFrame, {required bool pastTheFilm})?
  onStoppedInGap;

  /// Fired on [play], the run's playlist and first frame in hand, so the
  /// owner can have the warmer follow it from there.
  final void Function(
    List<StoryboardTimelineLayoutEntry> playlist,
    PlaybackScope scope,
    int startGlobalFrame,
  )?
  onPlaylistWarmRequested;

  /// Fired on [play] once the run is set and BEFORE it asks [waitsOn]
  /// whether it waits: the frame it starts from — so its sound is made
  /// ready there first (`AudioDeviceTransport`), and a run whose sound is on
  /// its way waits for it where it was put (playback-waits-for-its-sound).
  void Function(int startGlobalFrame)? onStartsAt;

  /// What lands before a run takes the canvas, and then starts it: the
  /// selection's open session, through 확정's door — the shell's
  /// (`CanvasSelectionCommands.landPendingMoveThen`). Null where nothing
  /// does.
  void Function(VoidCallback start)? landsBeforeARun;

  /// [start] — a press that starts a run — once what the canvas holds open
  /// has landed ([landsBeforeARun]); at once where nothing waits to.
  ///
  /// 🗣️F-615-Q2 (유저 2026-11-19, 「착지하고 나서 바꾼다」): with a range
  /// moved in the box and not confirmed, a run lands it first — behind the
  /// wait window, as 확정 lands it — and starts once the window is down.
  /// ↩️The run took the canvas's editing away, and the box's layer landed
  /// the range on the UI thread as it went: no window, no share told.
  void startOnceTheCanvasLands(VoidCallback start) {
    final land = landsBeforeARun;
    if (land == null) {
      start();
      return;
    }
    land(start);
  }

  /// The audio-master clock, set by the owner when a device transport
  /// carries playback. Read EVERY tick: non-null readings drive the
  /// picture from samples handed to the audio device ("the picture
  /// follows the sound"); null falls back to the wall-clock derivation.
  /// The ticker keeps running either way — it is the polling cadence, the
  /// clock is whose TIME gets shown.
  ///
  /// [frameTime] is the moment the frame the tick runs in is SHOWN
  /// ([frameShownAt]): the clock is read at THAT time, not at the moment
  /// the tick happens to run (`FrameTimeOnDevice`) — what is heard as the
  /// picture is seen. Null reads it now.
  ClockReading? Function({Duration? frameTime})? resolveAudioClock;

  /// Asked of every frame the run would go onto: whether its clock must
  /// WAIT for it — the frame's picture is not made yet, or (rendering first)
  /// what lies ahead of it is not. `placed` when someone PUT the run on the
  /// frame — play was pressed there, the ruler was dragged there — rather
  /// than its clock reaching it. Null = the clock never waits.
  ///
  /// 유저 2026-10-08: 「거슬리는건 재생했는데 재생바는 지나가고있는데 그림이
  /// 없어서 비어있다던가」 · 「안구워진곳에 닿으면 그 자리에서 만들어서
  /// 보여주기때문에 그 자리에서 멈췃다가 구워지면 이어서 재생」. The playhead
  /// does not pass a frame that is not there: it stands BEFORE it, on the
  /// last frame it showed ([playheadWay] — 유저 2026-10-15, F-365-Q1), and
  /// [lookAgain] is how it hears the picture has come. A run PUT on such a
  /// frame has shown nothing to stand on, and waits on the frame itself.
  /// ↩️It stood ON the frame it waited for, over a picture that was not
  /// that frame's: white paper, at every cut's head on the iPad (F-365).
  bool Function(int playlistFrame, {required bool placed})? waitsOn;

  /// Whether the run's picture at a frame is there — what the film shows a
  /// frame by (`TrackStackRun.frameIsThere`), asked here of the frame the
  /// playhead LEAVES: one whose picture never came while it stood there was
  /// never shown, the last whole frame standing in for it, and is dropped
  /// as surely as one it went over ([droppedFrames]). Null = every frame it
  /// stands on is shown.
  ///
  /// Only a clock that goes on without a picture leaves such a frame —
  /// skipping frames (유저 2026-10-15, F-365-Q2: 「컷을 넘을 때도 직전 그림을
  /// 남기고, 건너뛴 프레임 수를 재생 버튼 왼쪽에 빨갛게」); one that waits
  /// ([waitsOn]) leaves only frames it showed.
  bool Function(int playlistFrame)? frameIsThere;

  /// Whether a run behind its clock shows every picture all the same: it
  /// goes on onto the next frame, however far its clock is ahead, and puts
  /// its clock back to it — the sound with it ([onSeeked]). Null = it keeps
  /// time, dropping the frames it is late for ([playheadWay]). The first
  /// look after its clock starts is not behind it ([_behind]).
  ///
  /// 🗣️유저 2026-10-15 (F-364-Q1 b): 「하나도 안 건너뛴다 — 소리를 그림에 다시
  /// 맞춘다」 — the run that waits for its pictures, the default; and
  /// 10-16 (F-364-every-picture-even-when-late-Q1 a), the run that renders
  /// first too (`PlaybackWait.showsEveryPicture`).
  bool Function()? showsEveryPicture;

  /// Fired on every explicit seek with the clamped target frame — and where
  /// a run behind its clock puts its clock back to the frame it goes on
  /// onto ([showsEveryPicture]) — so a device transport can move without
  /// inferring the jump from frame deltas. (With the audio clock driving
  /// the picture, an un-forwarded seek would simply snap back to the
  /// device's position on the next tick.)
  void Function(int globalFrame)? onSeeked;

  TickerProvider? _vsync;

  /// The run's clock: looked at on every vsync — and a vsync it was only
  /// looked at on is not drawn ([LookingTicker]).
  late final LookingTicker _clock = LookingTicker(_onTick);

  final ValueNotifier<int?> _localFrameIndex = ValueNotifier<int?>(null);

  /// The playing cut's local frame index, `null` while playback is inactive.
  ///
  /// Playback-only signal for the timeline playhead: subscribing here lets
  /// the playhead follow every tick WITHOUT rebuilding the whole editor
  /// (never route ticks through the session's notifyListeners).
  ValueListenable<int?> get localFrameIndexListenable => _localFrameIndex;

  final ValueNotifier<int?> _globalFrameIndexNotifier = ValueNotifier<int?>(
    null,
  );

  /// The playlist-global frame index, `null` while playback is inactive.
  ///
  /// Superset signal of [localFrameIndexListenable]: it also fires on
  /// cross-cut seeks that happen to land on the same local frame (the
  /// storyboard playhead follows this one).
  ValueListenable<int?> get globalFrameIndexListenable =>
      _globalFrameIndexNotifier;

  final ValueNotifier<bool> _isActiveNotifier = ValueNotifier<bool>(false);

  /// Fires only when playback mode is entered/left — the canvas area swaps
  /// its content on this instead of listening to every tick (subscribing the
  /// whole canvas subtree to ticks rebuilt it at fps and caused real frame
  /// drops).
  @override
  ValueListenable<bool> get isActiveListenable => _isActiveNotifier;

  /// The playlist frame whose picture the run waits for: the one after the
  /// frame it stands on, or that frame itself where the run was put on it.
  /// Null while it does not wait.
  int? _waitingFor;

  /// Whether the run's clock stands, waiting for a picture ([waitsOn]).
  ///
  /// 🚨WAITING IS NOT PAUSED, and T28 stands: playing, or not. Nobody can
  /// put a run into this state or take it out — there is no button for it —
  /// and it ends by itself the moment the picture lands. [isPlaying] stays
  /// true through it; what stands is the clock, and with it the sound.
  bool get isWaiting => _waitingFor != null;

  /// The run, while one plays ([_Run]).
  _Run? _run;
  PlaybackScope _scope = PlaybackScope.activeCut;
  PlaybackLoopMode _loopMode = PlaybackLoopMode.loop;
  int _baseGlobalFrame = 0;

  /// Whether the run is behind its clock at a look and shows every picture
  /// ([showsEveryPicture]) — never at the first look after its clock starts
  /// ([_startTicker]).
  late final BehindItsClock _behind = BehindItsClock(
    () => showsEveryPicture?.call() ?? false,
  );
  int _currentGlobalFrame = 0;

  /// What the run counts off the way its playhead goes ([_countTheWay]).
  final PlayheadWayCount _way;

  /// Frames not shown to keep real time this pass ([PlayheadWayCount]).
  int get droppedFrames => _way.dropped;

  /// The frames a second the run showed this last second ([ShownPace]).
  double? get shownPerSecond => _run == null ? null : _way.pace.perSecond();

  /// Whether the run kept its clock this last second ([ShownPace]).
  bool get keepsItsClock => _run != null && _way.pace.keepsTime();

  /// 🚨★★★ T28 — PLAYING, OR NOT. There is no third state.
  ///
  /// 유저 확정 2026-08-13: 「재생, 일시정지상태의 **필요성을 못느끼겠음**.
  /// 삭제하고 **재생/정지 상태만** 남김 … 일시정지는 **버그도많고** 굳이?
  /// tvp에서도 일시정지기능 한번도 활용안해봄 … **비디오 재생이라면
  /// 일시정지가 의미가 있겠지만 애니메이션에서는 애초에 재생아닌상태가
  /// 일시정지상태나 다름없음**」
  ///
  /// ★The argument is about the domain, not about a button. A video's
  /// "where it stopped" is a state you have to keep; an animation's playhead
  /// is ALWAYS standing somewhere, so 「정지」 and 「일시정지」 were two names
  /// for one state. Removing pause deletes a state, not a feature.
  ///
  /// ⛔[isActive] and [isPlaying] are now the SAME question, and both stay
  /// only because half the codebase asks it each way. Anything written as
  /// `isActive && !isPlaying` describes a state that can no longer occur —
  /// treat such a gate as a bug rather than bringing pause back to satisfy
  /// it.
  bool get isActive => _run != null;

  @override
  bool get isPlaying => _run != null;
  PlaybackScope get scope => _scope;

  /// The track frame [playlistFrame] of this run shows ([window]): a take
  /// or a cue stated on the track lands where the picture and the sound
  /// are.
  int trackFrameOf(int playlistFrame) =>
      (_run?.window.trackStart ?? 0) + playlistFrame;

  PlaybackLoopMode get loopMode => _loopMode;
  set loopMode(PlaybackLoopMode mode) {
    if (_loopMode == mode) {
      return;
    }
    _loopMode = mode;
    notifyListeners();
  }

  List<StoryboardTimelineLayoutEntry> get playlist =>
      List.unmodifiable(_run?.playlist ?? const []);

  /// The stretch of its track the run plays; null while nothing plays.
  PlaybackWindow? get window => _run?.window;

  /// The frames of [window] the run's clock goes round, as [window] is.
  PlaybackLap? get lap => _run?.lap;

  PlaybackPosition? get position {
    final run = _run;
    if (run == null) {
      return null;
    }
    return resolvePlaybackPosition(
      playlist: run.playlist,
      globalFrameIndex: _currentGlobalFrame,
    );
  }

  /// The playlist frame the run stands on — where it stood last, once it
  /// has stopped.
  int get playlistFrame => _currentGlobalFrame;

  /// The run's frames ([PlaybackWindow.frames]); 0 while nothing plays.
  int get totalFrames => _run?.window.frames ?? 0;

  /// The workspace provides vsync (`PlaybackClockMount`), whatever lies on
  /// its floor; transport controls can call [play] before or after
  /// attachment (ticking starts once both are ready).
  void attachTicker(TickerProvider vsync) {
    _vsync = vsync;
    if (isPlaying && !isWaiting && !_clock.isRunning) {
      _startTicker();
    }
  }

  /// Lets the clock's ticker go — unless [vsync] names a provider that no
  /// longer holds it. A mount on its way out is let go of AFTER the one
  /// taking its place has attached (the tree mounts before it unmounts), and
  /// must not take the clock away from it.
  void detachTicker([TickerProvider? vsync]) {
    if (vsync != null && !identical(vsync, _vsync)) {
      return;
    }
    _stopTicker();
    _vsync = null;
  }

  /// Plays [scope] from [startGlobalFrame] — or round the frames of its
  /// track [selected] alone, from the first ([PlaybackLap.over]).
  void play({
    required PlaybackScope scope,
    int? startGlobalFrame,
    FrameSpan? selected,
  }) {
    final found = _runOf(scope);
    if (found == null || found.window.frames == 0) {
      return;
    }
    final onlyThese = PlaybackLap.over(found.window, selected);
    final lap = onlyThese ?? PlaybackLap.whole(found.window.frames);
    _begin(
      scope,
      (
        playlist: found.playlist,
        window: found.window,
        lap: lap,
        filmFrames: found.window.frames,
      ),
      at: onlyThese?.start ?? lap.clamp(startGlobalFrame ?? 0),
    );
  }

  /// Rolls the track under a take (record = play + capture) from its frame
  /// [from] on: the film and the bare track after it, until it is stopped —
  /// or, looping, the film as it plays there, where the take's frames up to
  /// [reach] are all the film's.
  ///
  /// 🗣️A take that comes to the film's end (card a-take-begun-past-the-end-
  /// of-the-film-is-thrown-away-Q1, 유저 2026-12-19): 「반복을 껐으면 계속
  /// 받는다」 — and looping, its one lap is the take (loop-record-takes-Q1,
  /// 유저 2026-09-25: 「한 바퀴에서 끝」).
  ///
  /// 🚨A ROLL GOES OVER THE VERY FRAMES THE TAKE LANDS ON, wherever on the
  /// track they lie (🗣️F-178, 유저 2026-09-24 「어디에 서있든 녹음가능하게
  /// 하고」), as a recorder runs on past the last clip. ↩️It was a [play],
  /// which takes a start past the film to its last frame and goes round at
  /// its end: a take pressed past it stood at the frame pressed, its run
  /// short of it, and what was spoken came to no length and was thrown away
  /// (card a-take-begun-past-the-end-of-the-film-is-thrown-away,
  /// 2026-12-19) — as a range past it was never come to, and one over its
  /// end was cut off there.
  void roll({required int from, required int reach}) {
    final film = _runOf(PlaybackScope.allCuts);
    if (film == null) {
      return;
    }
    if (_loopMode == PlaybackLoopMode.loop && reach <= film.window.frames) {
      play(scope: PlaybackScope.allCuts, startGlobalFrame: from);
      return;
    }
    final end = from + _untilItIsStopped;
    _begin(
      PlaybackScope.allCuts,
      (
        playlist: film.playlist,
        window: PlaybackWindow(
          trackId: film.window.trackId,
          trackStart: film.window.trackStart,
          frames: end,
        ),
        lap: PlaybackLap(start: from, endExclusive: end),
        filmFrames: film.window.frames,
      ),
      at: from,
    );
  }

  /// The frames of a run with no end of its own ([roll]): more than a year
  /// of them, and as samples still a whole number a 64-bit int holds.
  static const int _untilItIsStopped = 1 << 30;

  /// Whether the run stands past the film's end, over the bare track
  /// ([roll]).
  bool get isPastTheFilm => switch (_run) {
    null => false,
    final run => _currentGlobalFrame >= run.filmFrames,
  };

  /// The frames of [lap] that are the film's, the ones that show pictures —
  /// all of it but for a [roll] past the film's end; null where none is, or
  /// nothing plays.
  PlaybackLap? get lapOverTheFilm {
    final run = _run;
    if (run == null || run.lap.start >= run.filmFrames) {
      return null;
    }
    return run.lap.endExclusive <= run.filmFrames
        ? run.lap
        : PlaybackLap(start: run.lap.start, endExclusive: run.filmFrames);
  }

  /// [run], of [scope], begins on its frame [at].
  void _begin(PlaybackScope scope, _Run run, {required int at}) {
    _scope = scope;
    _run = run;
    _way.startAfresh();
    _currentGlobalFrame = at;
    onPlaylistWarmRequested?.call(run.playlist, scope, _currentGlobalFrame);
    onStartsAt?.call(_currentGlobalFrame);

    _standHere();
    _syncFrameNotifiers();
    _isActiveNotifier.value = true;
    notifyListeners();
  }

  /// The run stands on its frame by someone's hand — play was pressed
  /// there, the ruler was dragged there: its clock starts from this frame,
  /// or waits on it for its picture.
  void _standHere() {
    final waits = waitsOn?.call(_currentGlobalFrame, placed: true) ?? false;
    _waitingFor = waits ? _currentGlobalFrame : null;
    if (waits) {
      _stopTicker();
    } else {
      // A fresh ticker, so its elapsed epoch rebases on this frame.
      _startTicker();
    }
  }

  /// A picture landed, or the warmer came to rest: a run that waits looks
  /// again, and if it need wait no longer it goes on — onto the frame it
  /// waited for, which has a whole frame's time from here, as if the clock
  /// had been stopped and started (the media viewer's `_goesOn`).
  ///
  /// ⚠️The frame changes HERE, before anyone is told: the device is armed
  /// again from the frame the run stands on when it hears the wait end
  /// (`AudioDeviceTransport`), and that is the frame whose sound goes with
  /// the picture that came.
  void lookAgain() {
    final waitingFor = _waitingFor;
    if (waitingFor == null) {
      return;
    }
    if (waitsOn?.call(waitingFor, placed: false) ?? false) {
      return;
    }
    _waitingFor = null;
    _countTheWay(to: waitingFor, passed: 0);
    _currentGlobalFrame = waitingFor;
    _startTicker();
    _syncFrameNotifiers();
    notifyListeners();
  }

  /// Jumps playback to a frame of the currently playing cut (ruler scrubs
  /// during playback); keeps playing/paused state.
  void seekToLocalFrame(int localFrameIndex) {
    final run = _run;
    final current = position;
    if (run == null || current == null) {
      return;
    }
    final entry = entryLaying(run.playlist, current.globalFrameIndex);
    if (entry == null) {
      return;
    }
    final clamped = localFrameIndex.clamp(0, entry.duration - 1);
    seekToGlobalFrame(entry.startFrame + clamped);
  }

  /// Jumps playback to a playlist-global frame (storyboard ruler seeks can
  /// cross cut boundaries); keeps playing/paused state.
  void seekToGlobalFrame(int globalFrameIndex) {
    final run = _run;
    if (run == null) {
      return;
    }
    _currentGlobalFrame = run.lap.clamp(globalFrameIndex);
    _way.startAfresh();
    if (isPlaying) {
      _standHere();
    }
    onSeeked?.call(_currentGlobalFrame);
    _syncFrameNotifiers();
    notifyListeners();
  }

  /// ⛔`pause()` and `resume()` are GONE (T28). They were the two doors of a
  /// state this app does not have; see [isActive]. Stopping leaves the
  /// playhead exactly where it was — 「재생아닌상태가 일시정지상태나
  /// 다름없음」 is the whole argument, and it only holds if stop does not
  /// rewind.
  @override
  void stop() {
    if (!isActive) {
      return;
    }
    final lastPosition = position;
    final lastGlobal = _run == null ? null : _currentGlobalFrame;
    final pastTheFilm = isPastTheFilm;
    _stopTicker();
    _run = null;
    _waitingFor = null;
    _syncFrameNotifiers();
    _isActiveNotifier.value = false;
    notifyListeners();
    if (lastPosition != null) {
      onStopped?.call(lastPosition);
    } else if (lastGlobal != null) {
      onStoppedInGap?.call(lastGlobal, pastTheFilm: pastTheFilm);
    }
  }

  @override
  void dispose() {
    _stopTicker();
    _localFrameIndex.dispose();
    _globalFrameIndexNotifier.dispose();
    _isActiveNotifier.dispose();
    super.dispose();
  }

  void _syncFrameNotifiers() {
    _localFrameIndex.value = position?.localFrameIndex;
    _globalFrameIndexNotifier.value = _run == null
        ? null
        : _currentGlobalFrame;
  }

  /// The stretch of its track [play] would run for [scope] — the audio
  /// scrubber lays its sound over the same window, so scrubbed sound and
  /// played sound can never disagree about what sits where.
  PlaybackWindow? windowForScope(PlaybackScope scope) => _runOf(scope)?.window;

  /// What [play] would run for [scope] ([playbackRunOf]).
  ({List<StoryboardTimelineLayoutEntry> playlist, PlaybackWindow window})?
  _runOf(PlaybackScope scope) => playbackRunOf(
    resolveProject(),
    scope,
    activeCutId: resolveActiveCutId(),
    activeTrackId: resolveActiveTrackId(),
  );

  void _startTicker() {
    final vsync = _vsync;
    if (vsync == null) {
      return;
    }
    _baseGlobalFrame = _currentGlobalFrame;
    _behind.clockStarts();
    _clock.start(vsync);
  }

  /// The run goes on by its own clock from the frame it stands on: the
  /// device its clock was read from counts no more
  /// ([resolveAudioClock]), and the time it stood is nobody's to catch up.
  /// A run whose sound is on its way again stands at its next frame, as any
  /// does ([waitsOn]).
  void goOnByTheWallClock() {
    if (_run != null && !isWaiting) {
      _startTicker();
    }
  }

  /// Every way a run's clock ends — stopped, dragged, stood on a frame to
  /// wait, its view gone, the controller itself — comes through here.
  void _stopTicker() => _clock.stop();

  void _onTick(Duration elapsed) {
    final run = _run;
    if (run == null) {
      return;
    }
    final lap = run.lap;
    // 🚨ONE LAW FOR BOTH CLOCKS: each is read on EVERY vsync, so its frame
    // changes on the first vsync it is due on, and what it says is followed
    // the one way. (What looking that often costs the screen is not paid:
    // [LookingTicker].) ↩️For a day each slept between frames and a timer
    // woke it; before that the device was asked every 3ms off the ticker.
    // Both changed frames late — `LookOnlyFrames` has the measurements.
    //
    // ⚠️In the app the device's is the clock of every run, silent ones
    // too: an empty schedule uploads like any other and rides the device.
    // When the app's frames fall behind it, playback frames are dropped —
    // the sound is not made to wait for them — unless the run shows every
    // picture ([showsEveryPicture]): then the sound is put back to the
    // picture. It waits only where the picture itself is not made
    // ([waitsOn]), and then the device is stopped with the clock
    // ([isWaiting]).
    final says =
        resolveAudioClock?.call(frameTime: frameShownAt()) ??
        _wallClock(elapsed, lap);
    final shown = _currentGlobalFrame;
    final everyPicture = _behind.look();
    if (says.ended && _loopMode == PlaybackLoopMode.once) {
      _endAt(lap, everyPicture: everyPicture);
    } else {
      // A reading past either end is the end it is past; a step back is the
      // lap wrapping, and [_goTo] goes round the end to it.
      _goTo(lap.clamp(says.globalFrame), lap, everyPicture: everyPicture);
    }
    if (_currentGlobalFrame != shown) {
      lookChangedWhatItShows();
    }
  }

  /// What the wall clock says [elapsed] after the run's ticker started on
  /// [_baseGlobalFrame]: the frames that time holds, folded into the run.
  ClockReading _wallClock(Duration elapsed, PlaybackLap lap) {
    final frame =
        _baseGlobalFrame + elapsedToGlobalFrame(elapsed, resolveFrameRate());
    return ClockReading(
      globalFrame: lap.fold(frame),
      ended: frame >= lap.endExclusive,
    );
  }

  /// A run that plays once has run out: it stops on its lap's last frame —
  /// once that frame has been shown. (A run that shows every picture and was
  /// behind its clock has frames still to show, and goes on to them.)
  void _endAt(PlaybackLap lap, {required bool everyPicture}) {
    _goTo(lap.last, lap, everyPicture: everyPicture);
    if (!isWaiting && _currentGlobalFrame == lap.last) {
      stop();
    }
  }

  /// The clock says [frame]. The run goes there — unless a frame on the way
  /// has no picture yet, and then it stands before THAT frame ([waitsOn],
  /// [playheadWay]) — or it shows [everyPicture] and goes on one frame
  /// ([showsEveryPicture], [_behind]).
  void _goTo(int frame, PlaybackLap lap, {required bool everyPicture}) {
    final (:stands, :passed, :waitsFor) = playheadWay(
      from: _currentGlobalFrame,
      to: frame,
      lap: lap,
      waitsOn: (next) => waitsOn?.call(next, placed: false) ?? false,
      everyPicture: everyPicture,
    );
    _countTheWay(to: stands, passed: passed);
    if (waitsFor != null) {
      _waitFor(waitsFor, standing: stands);
    } else if (stands != frame) {
      _putTheClockBackTo(stands);
    } else {
      _setFrame(stands);
    }
  }

  /// The run stands on [frame], short of where its clock got to
  /// ([showsEveryPicture]), and its clock is put back to it: the wall clock
  /// starts afresh there, and the device is moved there as a seek moves it
  /// ([onSeeked]) — the sound put back to the picture, as a run that waited
  /// for a picture goes on with it ([lookAgain]).
  void _putTheClockBackTo(int frame) {
    _way.fellBehind();
    _setFrame(frame);
    _startTicker();
    onSeeked?.call(frame);
  }

  /// The playhead goes from where it stands [to] where its clock's way
  /// ([_goTo]) or its wait ([lookAgain]) took it, over [passed] frames:
  /// counted as [PlayheadWayCount.went] has it, the frame it leaves shown
  /// where its picture was there ([frameIsThere]).
  void _countTheWay({required int to, required int passed}) {
    if (to == _currentGlobalFrame) {
      return;
    }
    final shown = frameIsThere?.call(_currentGlobalFrame) ?? true;
    _way.went(back: to < _currentGlobalFrame, passed: passed, shown: shown);
    PlayheadTrace.stepped(
      from: _currentGlobalFrame,
      to: to,
      passed: passed,
      leftShown: shown,
      dropped: _way.dropped,
    );
  }

  /// The run stands on [standing], where its way stopped, and its clock
  /// with it until [frame]'s picture comes ([lookAgain]).
  void _waitFor(int frame, {required int standing}) {
    _way.fellBehind();
    _waitingFor = frame;
    _stopTicker();
    _currentGlobalFrame = standing;
    _syncFrameNotifiers();
    notifyListeners();
  }

  void _setFrame(int frame) {
    if (frame == _currentGlobalFrame) {
      return;
    }
    _currentGlobalFrame = frame;
    _syncFrameNotifiers();
    notifyListeners();
  }
}
