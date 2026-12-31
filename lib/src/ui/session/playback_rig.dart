// The machinery a run of the film needs: the transport state machine, the
// three audio paths that may carry it, the warmer that fills the cache in
// front of it and the budget that trims what it leaves behind.
//
// Its own object since round 8 (G1, 2026-09-06). ⛔What is NOT here is the
// session's REACTION to a run — where the playhead lands, which cut goes
// active, what a take does when the transport stops. Those touch the
// selection, the standing row and the voice recorder, so they stay with
// the session and arrive here as the three callbacks the transport was
// always shaped to take. Keeping them out is also what keeps this
// acyclic: `Standing` and `RangeSelections` reach IN here for the warmer,
// and if the rig reached back out for `selectCut` neither could be built.


import 'package:flutter/foundation.dart' show Listenable, ValueListenable;

import '../../services/flutter_test_run.dart';
import '../../services/persistence/app_memory_settings.dart';
import '../../models/cut_id.dart';
import '../../models/pasteboard_bounds.dart' show PasteboardReach;
import '../../models/project_background.dart';
import '../../models/playback_mode.dart';
import '../../models/storyboard_timeline_layout.dart';
import '../../native/app_gpu_engine.dart' show StandsOnTheAppsEngine;
import '../../native/qa_audio_device.dart'
    show QaAudioDevice, audioDeviceUnlessTesting;
import '../audio/audio_conform_store.dart';
import '../debug/film_frames.dart';
import '../debug/measurement_mode.dart';
import '../shiage/shiage_view.dart';
import '../audio/sound_cannot_play.dart';
import '../playback/audio_device_transport.dart';
import '../playback/audio_scrubber.dart';
import '../../services/playback/frame_demand.dart';
import '../../services/playback/playback_frame_mapping.dart';
import '../../services/playback/playback_wait.dart';
import '../../models/composite_tree.dart';
import '../canvas/canvas_layer_stack_view.dart' show CanvasStackRow;
import '../playback/frame_pictures.dart';
import '../playback/canvas_playback_controller.dart';
import '../playback/playback_prerender_scheduler.dart';
import '../playback/playback_transport.dart';
import 'editor_voice_recording.dart';
import 'movie_cel_hydrator.dart';
import 'playback_cache_budget.dart';
import 'project_settings.dart';
import 'render_caches.dart';
import 'editor_app_settings.dart';
import 'session_roles.dart';

/// Playback's own machinery: the transport, its audio paths, the
/// prerender warmer and the cache budget that follows them.
class PlaybackRig implements PlaybackRun {
  PlaybackRig({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required TimelineAccess timeline,
    required EditorAppSettings appSettings,
    required RenderCaches renderCaches,
    required ProjectSettings settings,
    required ValueListenable<ShiageView> shiage,
    required EditorVoiceRecording voiceRecording,
    required AudioConformStore audioConformStore,
    required MovieCelHydrator movieCels,
    required void Function(PlaybackPosition lastPosition) onStopped,
    required void Function(int globalFrame, {required bool pastTheFilm})
    onStoppedInGap,
    required void Function(
      List<StoryboardTimelineLayoutEntry> playlist,
      PlaybackScope scope,
      int startGlobalFrame,
    )
    onPlaylistWarmRequested,
    required List<CompositeNode<CanvasStackRow>> Function(
      DemandedPicture picture,
    )
    stackOf,
    required Object Function() treeStamp,
    required CutId? Function() cutStoodIn,
    required bool Function() framesInFlight,
  }) : _stackOf = stackOf,
       _treeStamp = treeStamp,
       _cutStoodIn = cutStoodIn,
       _framesInFlight = framesInFlight,
       _project = project,
       _selection = selection,
       _changes = changes,
       _timeline = timeline,
       _appSettings = appSettings,
       _renderCaches = renderCaches,
       _settings = settings,
       _shiage = shiage,
       _voiceRecording = voiceRecording,
       _audioConformStore = audioConformStore,
       _movieCels = movieCels,
       _onStopped = onStopped,
       _onStoppedInGap = onStoppedInGap,
       _onPlaylistWarmRequested = onPlaylistWarmRequested;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ChangeSink _changes;
  final TimelineAccess _timeline;
  final EditorAppSettings _appSettings;
  final RenderCaches _renderCaches;
  final ProjectSettings _settings;

  /// How the finishing panel shows the canvas ([ShiageView]).
  final ValueListenable<ShiageView> _shiage;
  final EditorVoiceRecording _voiceRecording;
  final AudioConformStore _audioConformStore;
  final MovieCelHydrator _movieCels;
  final void Function(PlaybackPosition lastPosition) _onStopped;
  final void Function(int globalFrame, {required bool pastTheFilm})
  _onStoppedInGap;
  final void Function(
    List<StoryboardTimelineLayoutEntry> playlist,
    PlaybackScope scope,
    int startGlobalFrame,
  )
  _onPlaylistWarmRequested;

  /// The tree a cut's frame stacks on the screen while a run plays it — the
  /// session's editing canvas answers — or its ghosts, the onion's
  /// ([FramePictures.stackOf]).
  final List<CompositeNode<CanvasStackRow>> Function(DemandedPicture picture)
  _stackOf;

  /// What the trees [_stackOf] stacks read past their cut, page and
  /// cels ([FramePictures.treeStamp]).
  final Object Function() _treeStamp;

  /// The cut whose frames' trees [_stackOf] stacks read more than their
  /// cut ([FramePictures.cutStoodIn]).
  final CutId? Function() _cutStoodIn;

  final bool Function() _framesInFlight;

  @override
  bool framesInFlight() => _framesInFlight();

  // ── what the screen shows a frame from ──────────────────────────────

  /// A frame as every screen shows it — the canvas a cut, the track stack
  /// the film: its one picture, made once ahead of the playhead.
  /// ↩️The screens stacked a frame from its rows' images, each at the level
  /// that frame was drawn at (`CanvasPictures`), and the film before that
  /// from a composite per frame beside them.
  late final FramePictures framePictures = FramePictures(
    store: _renderCaches.framePictureStore,
    layerImages: _renderCaches.layerFrameImageCache,
    stackOf: _stackOf,
    treeStamp: _treeStamp,
    cutStoodIn: _cutStoodIn,
    framesInFlight: _framesInFlight,
    pageOf: (picture) => switch (picture.ghosts) {
      // The shot's own space: the camera frame's pixels, with nothing past
      // them — the film shows none — and no paper or look of the canvas's.
      FrameGhosts.nameTags => (
        canvasSize: _project.repository.requireProject().cameraSize,
        pasteboardReach: PasteboardReach.none,
        paintPaper: false,
        paperBackground: paperShown,
        look: null,
      ),
      FrameGhosts.none || FrameGhosts.alone || FrameGhosts.inPlace => (
        canvasSize: picture.cut.canvasSize,
        pasteboardReach: _project.repository.requireProject().pasteboardReach,
        paintPaper: picture.paintPaper,
        paperBackground: paperShown,
        look: _shiage.value.lookOver(_selection.activeLayerId),
      ),
    },
    line: playbackCache,
  );

  @override
  FramePictures get pictures => framePictures;

  /// The paper a screen shows a cut on: a colour window's in flight, which
  /// rides the channel the tree stamp holds (F-620-Q1), and the finishing
  /// panel's over that (🗣️I-213 「캔버스 용지색 간단 전환」) — what a frame
  /// is painted on, and whether an absent paper's checkerboard lies under
  /// it. ⛔Not the planes: the paper pill's swatch, the eyedropper and a
  /// saved picture read the paper the project holds.
  ProjectBackground get paperShown =>
      _shiage.value.paperOver(_settings.shownPlanes.paper);

  @override
  ValueListenable<bool> get handOn => prerenderScheduler.handOn;

  /// Whether the canvas shows the run — a cut played alone, through the
  /// camera or not — and not the track stack, which shows the whole film.
  bool get playsOnTheCanvas =>
      !(playback.isActive && playback.scope == PlaybackScope.allCuts);

  // ── the playback cache budget: its own object ───────────────────────
  //
  // A collaborator (session/playback_cache_budget.dart). It reads the
  // transport off this rig, which is why the rig builds it rather than
  // being handed one.
  late final PlaybackCacheBudget playbackCache = PlaybackCacheBudget(
    project: _project,
    renderCaches: _renderCaches,
    run: this,
  );

  late final PlaybackPrerenderScheduler prerenderScheduler =
      PlaybackPrerenderScheduler(
        pictures: framePictures,
        resolveCut: _project.cutById,
        room: playbackCache,
        // Widget tests: zero idle delay, like before R13-3 — the
        // quiet-window polls otherwise leave a pending gate timer at
        // teardown (the session's tearDown dispose runs AFTER the
        // binding's timer invariant). The debounce/hold semantics have
        // their own scheduler unit tests with injected delays.
        //
        // Production: 1200ms (R13-4) — during an active work session the
        // warmer resumes only in REAL pauses; per-tile abort granularity
        // covers whatever still collides at the resume boundary. A run
        // that PLAYS does not wait it out ([FrameDemand.yieldsToEditing]).
        //
        // 🔬AI 가 잰 값 — kept, the shortest that cost the pen nothing
        // (관제 2026-11-20 R13-4: 「the shortest harmless value」). On the
        // Surface Pro 11, S5_BA cut 352, profile: the band dropped by a
        // blur new each pause on a drawn row, strokes started 300 / 600 /
        // 900 ms after the last one ended — frames past 16.7 ms in a
        // stroke, its run's first (cold) one apart: 1200 → 0 of 46, 800 →
        // 1 of 46, 400 → 2 of 69 (22.2 ms), 0 → 4 of 23 (32.0 ms). The
        // band is full again ~0.8 s sooner at 400. ⛔Not shortened on that
        // without the user: the pen's frame is theirs to trade
        // (`cel_number_probe_test.dart` pstroke, CN_PSTROKE_BLUR=1, on the
        // branch measure/measure-drag-value). 🗣️F-620-Q7 (유저 2026-11-20
        // 13:13): 「1.2초 그대로」.
        //
        // ⚠️MUTANT SURVIVES, wrong axis (2026-09-08): swapping the two
        // branches leaves every suite green. What the DELAY does is pinned
        // by the scheduler's own unit tests, which inject a duration; this
        // line only picks which one, and no suite that names the rig arms
        // the quiet-window poll. A test that noticed would have to assert
        // on a timer, which is the shape those unit tests already are.
        idleDelay: underFlutterTest
            ? Duration.zero
            : const Duration(milliseconds: 1200),
        // Widget tests: the walk steps aside by a microtask, for the same
        // teardown (card a-test-lending-the-real-clock-leaves-the-warmer-
        // running, 11-16). A test that lends the real clock — a screen's
        // pixels read, a file waited out — lets the engine make a picture
        // there, and the walk lands it in the pump after the body, which
        // runs no time: the zero timer it stepped aside on was found
        // pending once the tree was gone, 「A Timer is still pending」, the
        // busier the machine the likelier — and every such test had to stop
        // the warmer by hand (`a_warmer_handed_the_real_clock_ends_with_the_
        // test_test`). That pump runs a microtask. How a step lets the
        // event loop in is the scheduler's own tests', which keep the timer.
        yieldsToTheEventLoop: !underFlutterTest,
        // A movie kept as a reference decodes before its frame composes —
        // and the cut the walk is on keeps its movies open
        // ([MovieCelHydrator.hydrate]).
        beforeCompose: (cut, frameIndex) =>
            _movieCels.hydrate(cut, frameIndex, keeps: this),
        onionPlacement: () => _appSettings.onionSkinSettings.value.placement,
        stepsAhead: _stepsAhead,
      );

  @override
  FrameDemand? get demand => prerenderScheduler.demand;

  /// How many steps on from the playhead the warmer makes pictures: this
  /// machine's 「앞서 만들기(초)」 ([AppMemorySettings.aheadSeconds], 유저
  /// 2026-12-04 Q4 · Q5) at the project's frame rate — a run steps by the
  /// playlist's frames.
  int _stepsAhead() {
    final rate = _settings.projectFrameRate;
    final seconds = AppMemory.settings.value.aheadSeconds;
    return (seconds * rate.numerator / rate.denominator).ceil();
  }

  /// What a run does at a frame whose picture is not made yet
  /// ([PlaybackMode]).
  ///
  /// A project setting kept beside the project and not in it, as the
  /// playback quality whose seat it took was (유저 답
  /// playback-quality-undo-Q1 「언두 안 됨 — 보기 설정처럼(저장은 됨)」):
  /// picking one is no edit.
  PlaybackMode get playbackMode => _playbackMode;
  PlaybackMode _playbackMode = defaultPlaybackMode;

  void setPlaybackMode(PlaybackMode mode) {
    if (_playbackMode == mode) {
      return;
    }
    _playbackMode = mode;
    // A run that waits under the old mode may not wait under the new one.
    playback.lookAgain();
    _changes.notifyChanged();
  }

  /// Whether a run's clock waits — for its picture, the mode read against
  /// what the warmer has made of the run it follows, or for its sound — and
  /// whether a run behind its clock shows every picture.
  late final PlaybackWait _wait = PlaybackWait(
    mode: () => playbackMode,
    pictureIsThere: pictureIsThere,
    aheadIsFilled: () => prerenderScheduler.isResting,
    soundIsComing: () => audioDeviceTransport.soundIsComing,
  );

  /// Whether the run's picture at [playlistFrame] is there to show — or can
  /// never be — or null while the warmer follows no run, and so nothing
  /// would ever say one had come. What the run's clock asks of a frame
  /// before it goes on ([_wait]), and what a frame is shown by
  /// ([frameIsThere]).
  bool? pictureIsThere(int playlistFrame) {
    final wanted = prerenderScheduler.demand;
    return wanted is PlayingDemand
        ? prerenderScheduler.has(wanted.picturesOf(playlistFrame))
        : null;
  }

  /// Whether the run's frame at [playlistFrame] goes up when asked for: its
  /// picture is there — or nothing makes the run's pictures, and what the
  /// cuts hold is all there will be. What the film changes frames by
  /// (`TrackStackRun.frameIsThere`) and what the run's clock counts a frame
  /// it leaves by ([CanvasPlaybackController.frameIsThere]) — one answer,
  /// so the count is of the frames the screen did not show.
  bool frameIsThere(int playlistFrame) => pictureIsThere(playlistFrame) ?? true;

  /// How many steps on the playing run shows [cutId]'s frame [frameIndex] —
  /// its own order ([FrameDemand.stepOf]), the one its pictures are made in
  /// and let go by — or null for a frame it does not show, and while the
  /// warmer follows no run that plays: what the timeline's substrate tiles
  /// are let go by (`TimelineGridTileStore`).
  int? stepsUntilShown(CutId cutId, int frameIndex) {
    final wanted = prerenderScheduler.demand;
    return wanted is PlayingDemand ? wanted.stepOf(cutId, frameIndex) : null;
  }

  /// The question the run's clock asks of every frame it would stand on
  /// ([CanvasPlaybackController.waitsOn]).
  bool _waitsOn(int playlistFrame, {required bool placed}) {
    if (placed) {
      // A run put somewhere has the warmer look at that place — awake or at
      // rest, it comes to rest again and says so, which is what a run that
      // fills before it goes waits to hear. The playhead moving wakes it
      // too, but a run dragged onto the frame it already stands on moves
      // nothing.
      prerenderScheduler.wake();
    }
    return _wait.holds(playlistFrame, placed: placed);
  }

  /// Canvas playback state machine; only the playback view and transport
  /// controls listen (the session playhead syncs once on stop).
  @override
  late final CanvasPlaybackController playback = CanvasPlaybackController(
    resolveProject: _project.repository.requireProject,
    resolveActiveCutId: () => _timeline.editingSession.activeCutId,
    resolveActiveTrackId: () => _selection.selectedTrackId,
    resolveFrameRate: () => _settings.projectFrameRate,
    onStopped: _onStopped,
    onStoppedInGap: _onStoppedInGap,
    onPlaylistWarmRequested: _onPlaylistWarmRequested,
  )
    ..waitsOn = _waitsOn
    ..frameIsThere = frameIsThere
    ..showsEveryPicture = _wait.showsEveryPicture;

  /// Everything in the app that plays, so the actuation gate can ask ONE
  /// object 「누가 재생 중인가」 and stop it.
  ///
  /// 🚨★★★Here rather than on the session because this is playback's own
  /// machinery, and because the gate and the media viewers both reach it
  /// through `session.playbackRig` — the same door the canvas already uses.
  /// ⛔Do not give a surface its own copy: a second registry is a second
  /// answer to the same question, and exclusive playback (유저 09-07) is
  /// only ONE law while there is only one list.
  late final PlaybackTransports transports = PlaybackTransports()
    ..add(playback);

  /// The user's own A/V correction in samples at [sampleRate] — the residual
  /// no device report accounts for (screen pipeline, Bluetooth, an AV
  /// receiver), taken off by every clock that reads what the device has
  /// played (`HeardOnTheDevice`): the canvas's transport, and the media
  /// viewer's sound.
  int userOffsetSamples(int sampleRate) =>
      _appSettings.audioSyncSettings.value.offsetSamples(
        sampleRate: sampleRate,
        frameRateNumerator: _settings.projectFrameRate.numerator,
        frameRateDenominator: _settings.projectFrameRate.denominator,
      );

  /// The output [audioDeviceTransport] plays on: [audioDeviceUnlessTesting],
  /// or what a test hands in — a device IT opened on the null backend, so
  /// the bench can hear a run the session plays (the transport's own tests
  /// hand theirs in the same way). ⛔Never the hardware: the transport plays
  /// on an open device as it stands and opens only a closed one — ahead of
  /// a run or at it — or reopens one open for another output setting, which
  /// a test that hands one in leaves alone.
  QaAudioDevice? Function() debugTransportOutput = audioDeviceUnlessTesting;

  /// The native device transport (audio program wiring): when it carries a
  /// run, playback rides the audio master clock — the picture follows the
  /// samples handed to the device, and cumulative drift is structurally
  /// zero. A run whose sound is on its way waits for it ([_wait]); one with
  /// no output plays without sound.
  ///
  /// 🗣️유저 2026-10-16 (se-fallback-opens-the-original-path-Q2): 「대체
  /// 재생을 안 쓰고, 소리가 준비될 때까지 기다린다」. ↩️A run the device did
  /// not carry stood down onto the platform players (`AudioPlaybackSync`),
  /// on the wall clock — playback stopped calling them in
  /// playback-waits-for-its-sound, and the stack and its `audioplayers`
  /// went with se-fallback-opens-the-original-path (2026-10-23).
  late final AudioDeviceTransport audioDeviceTransport = AudioDeviceTransport(
    controller: playback,
    resolveFrameRate: () => _settings.projectFrameRate,
    resolveProject: () => _project.repository.currentProject,
    conformStore: _audioConformStore,
    // Widget tests must never open a real OS audio device.
    resolveDevice: () => debugTransportOutput(),
    resolveUserOffsetSamples: userOffsetSamples,
    resolveRecordingMutedLayerIds: () => _voiceRecording.recordingMutedLayerIds,
    resolveCueClips: () => _voiceRecording.voiceRecordCueClips,
    resolveOutputDeviceName: () =>
        _appSettings.audioSyncSettings.value.outputDeviceName,
  );

  /// Why the sound at [filePath] cannot be played — the one verdict
  /// ([AudioConformStore.cannotPlayAt]) at the rate a run plays at
  /// ([AudioDeviceTransport.soundRate]): what a sound's cell shows, before
  /// any run as well as during one (playback-says-the-sound-it-cannot-play,
  /// 유저 2026-10-17: 「재생하지 않을 때도 늘」).
  SoundCannotPlay? soundCannotPlay(String filePath) => _audioConformStore
      .cannotPlayAt(filePath, audioDeviceTransport.soundRate);

  /// Fires when [soundCannotPlay]'s answers may have moved: a conform or a
  /// conversion landed, or a run armed the output at another rate.
  late final Listenable soundsMoved = Listenable.merge([
    _audioConformStore,
    audioDeviceTransport.armedRate,
  ]);

  /// The output/input device lists for the Preferences pickers (AUDIO-PRO
  /// R4); empty without a native binary (widget tests, engine-less runs).
  List<({String name, bool isDefault})> audioDevicesOf({
    required bool capture,
  }) =>
      audioDeviceUnlessTesting()?.devicesOf(capture: capture) ?? const [];

  /// Scrubbing the playhead plays each crossed frame's slice of the mix
  /// (2D): one `play(frame, frame+1)` per crossed frame on the same
  /// transport playback uses. Stands down silently without a device or
  /// resident PCM — the scrub stays visual-only, as before.
  late final AudioScrubber audioScrubber = AudioScrubber(
    controller: playback,
    resolveFrameRate: () => _settings.projectFrameRate,
    resolveProject: () => _project.repository.currentProject,
    conformStore: _audioConformStore,
    // Widget tests must never open a real OS audio device.
    resolveDevice: audioDeviceUnlessTesting,
    resolveRecordingMutedLayerIds: () => _voiceRecording.recordingMutedLayerIds,
    resolveOutputDeviceName: () =>
        _appSettings.audioSyncSettings.value.outputDeviceName,
  );

  /// The run went to its next film frame: marked for the debug window's
  /// FILM line ([FilmFrames]) while that window is up.
  void _markAFilmFrame() {
    if (MeasurementMode.debugWindow.value &&
        playback.globalFrameIndexListenable.value != null) {
      FilmFrames.changed();
    }
  }

  void attach() {
    audioDeviceTransport.attach();
    // The warmer rests once what is wanted is made, or no more fits; a
    // playhead that moves on is what it looks again for.
    playback.globalFrameIndexListenable.addListener(prerenderScheduler.wake);
    playback.globalFrameIndexListenable.addListener(_markAFilmFrame);
    playback.isActiveListenable.addListener(_onRunToggled);
    // A run that waits looks again whenever the warmer says the answer
    // may have changed: a picture landed, one was given up on, or it has
    // come to rest — which is what a run that renders first waits for.
    prerenderScheduler.changes.addListener(playback.lookAgain);
    // A picture made of a revision an edit left is asked for by no key
    // again (F-569).
    _renderCaches.brushFrameStore.celPixelRevision.addListener(
      framePictures.letGoOfLeftRevisions,
    );
    _onTheEngine.start();
  }

  /// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「장치를 잃으면 앱은 꺼지지
  /// 않고 새 장치를 열어 사본으로 되살린다」 — the frames' pictures are laid
  /// with the app's engine's tools (`RenderCaches.framePictureStore`), and
  /// go with that engine ([FramePictures.letGoWithTheirEngine]); the warmer
  /// looks again from the start, nothing it walked over being there.
  late final StandsOnTheAppsEngine _onTheEngine = StandsOnTheAppsEngine(
    letGo: () {
      framePictures.letGoWithTheirEngine();
      prerenderScheduler.wake(fromTheStart: true);
    },
  );

  /// A run that ends is followed no further. What is wanted next is the
  /// session's to say — its warm of the cut the playhead lands on — and
  /// until it does nothing is.
  void _onRunToggled() {
    if (!playback.isActive) {
      prerenderScheduler.cancel();
    }
  }

  /// ⚠️The ORDER is the same one the session's `dispose` used to spell:
  /// the scrubber comes off the transport before the transport and the
  /// controller they ride go down. [transports] joins the front of that
  /// rule for the same reason — it holds a listener on
  /// [CanvasPlaybackController.isActiveListenable], which [playback]
  /// disposes.
  void dispose() {
    _onTheEngine.stop();
    _renderCaches.brushFrameStore.celPixelRevision.removeListener(
      framePictures.letGoOfLeftRevisions,
    );
    prerenderScheduler.changes.removeListener(playback.lookAgain);
    playback.isActiveListenable.removeListener(_onRunToggled);
    playback.globalFrameIndexListenable.removeListener(_markAFilmFrame);
    playback.globalFrameIndexListenable.removeListener(
      prerenderScheduler.wake,
    );
    transports.dispose();
    audioScrubber.dispose();
    audioDeviceTransport.dispose();
    playback.dispose();
    prerenderScheduler.dispose();
    framePictures.dispose();
  }
}
