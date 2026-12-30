import 'dart:async' show scheduleMicrotask, unawaited;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '../../core/stroke_by_the_span.dart';
import '../../core/stroke_times.dart';
import '../../core/the_newest_kept.dart';
import '../canvas/picture_up_view.dart' show PicturesUpTogether;
import 'engine_behind.dart';
import 'measurement_mode.dart';
import 'picture_writes.dart';
import 'screen_asked.dart';

/// What the frame that showed a step or a landing did ([StrokeSteps]): how
/// the pictures shown in it took their changes ([PictureWrites]), and the
/// ask of the newest screen shown in it — null where no screen drew
/// ([ScreenAsked]).
typedef FrameDid = ({PictureWritesCounted wrote, ScreenAsk? asked});

/// The newest stroke's first step ([StrokeSteps.firstStep]), in
/// microseconds from its press: when the press's own handling was done
/// (the stroke armed), when the step's first dab was queued, when the
/// frame that showed the step was [built] — its build, layout and paint
/// through — and when it was up — with how long that dab was held, the
/// submits behind as the step went out ([EngineBehind]), and what that
/// frame did. [built], [up] and [did] are null till that frame is up.
typedef FirstStep = ({
  int armed,
  int dab,
  int held,
  int? built,
  int? up,
  int? behind,
  FrameDid? did,
});

/// The newest stroke's landing ([StrokeSteps.landing]), in microseconds
/// from the lift that landed it: when its commit was done — the lift's own
/// handling, the engine's word on what each tile became waited for in it —
/// and when the frame after it was [built] and up, null till then; with
/// the submits behind once it was committed ([EngineBehind]), and what that
/// frame did.
typedef Landing = ({
  int commit,
  int? built,
  int? up,
  int? behind,
  FrameDid? did,
});

/// 🔬A STROKE'S STEPS, AS THE SCREEN SHOWS THEM: how many a second, how many
/// dabs each carried, how long the first of its dabs waited for it to go
/// out, and how long from that dab to the frame that showed it being up.
/// The frame statistics read these (`FrameStats`, Settings ▸ Debug), and
/// nothing is counted while they are off — but what the newest stroke
/// did by the span, told through the same doors ([StrokeByTheSpan]):
/// that is counted always — and how late a hand's strokes are seen, in the
/// builds that write it down ([StrokeTimes]).
///
/// 🗣️유저 2026-11-23, build 1101 on a Galaxy Tab out of this machine's reach
/// (card the-galaxy-tab-canvas-went-slow-on-build-1095): 「그을수록
/// 같은선안에서 점점 느려지고 … 선떼고 5초뒤에 그은게 한번에 나오는정도」, then
/// 「몇번을 임시빌드로 테스트하게 만드는거냐고 … 모든가능성 철저하게 검사해서
/// 디버그화면 만들면되지」 — and 관제 23:24: 쌓인 걸음 · 걸음마다 합친 답 수 ·
/// 펜 표본에서 화면까지의 지연, with nothing waited for to read them.
///
/// 🔬AND A STROKE'S FIRST STEP AND ITS LANDING, APART ([firstStep],
/// [landing]): 🗣️H67 on that tablet (card
/// the-start-of-every-stroke-stalls-on-the-galaxy-tab) — the start of every
/// stroke stalls, then draws, zoomed past 100% too. A percentile over the
/// steps kept asks one of a stroke's hundreds; a first step and a landing
/// are told whole — the press's handling, the opening's wait, the hold,
/// the GPU's backlog, and how the frame that showed it wrote its picture.
///
/// 🔬AND WHEN THAT FRAME WAS BUILT, APART FROM WHEN IT WAS UP (검증/메인PC
/// 12-03 12:58, build 1106 on that tablet): the first stroke after the app
/// opened was up 94–121 ms from its press, its step out at 5.6 — the
/// press handled in 1.1, its dab held for the frame 4.5 — and the slowest
/// screen of the window finished in 36. What the rest went to — the frame
/// that showed the step being built, or the pictures it asked for being
/// drawn and heard — was one number; [FirstStep.built] parts it.
abstract final class StrokeSteps {
  /// How many steps the lists keep: a second or two of a stroke's.
  static const int stepsKept = 240;

  /// How many strokes' first steps [firstUpMicros] keeps.
  static const int strokesKept = 24;

  /// How many of the newest stroke's steps [newestStrokeUpMicros] keeps: a
  /// minute of them, at a step a frame of 60.
  static const int strokeStepsKept = 3600;

  /// The steps counted in all, and the dabs they carried.
  static int get stepsCounted => _stepsCounted;
  static int _stepsCounted = 0;

  static int get dabsCounted => _dabsCounted;
  static int _dabsCounted = 0;

  /// The dabs of each of the newest steps, oldest first.
  static List<int> get dabsKept => List.unmodifiable(_dabs);
  static final _dabs = TheNewest<int>(stepsKept);

  /// How long each of the newest steps' first dab waited for the step to
  /// go out, in microseconds — a frame of the canvas's being drawn holds
  /// it (`_BrushEditOverlay.stepPendingOverlayDabs`).
  static List<int> get heldMicros => List.unmodifiable(_held);
  static final _held = TheNewest<int>(stepsKept);

  /// How long from each of the newest steps' first dab to the frame that
  /// showed the step being up, in microseconds — the pen's line on the
  /// screen as late as it is.
  static List<int> get upMicros => List.unmodifiable(_up);
  static final _up = TheNewest<int>(stepsKept);

  /// [upMicros] of the newest stroke's steps alone, from its press, in the
  /// order they went out — its newest [strokeStepsKept] —: whether a
  /// stroke's steps come up later as it goes on.
  ///
  /// 🗣️관제 2026-11-24 (card the-start-of-every-stroke-stalls-on-the-galaxy-
  /// tab): a big brush's pen→up p95 rose 44 → 102 ms along one stroke on
  /// the emulator, and read again with the app opened afresh it was flat
  /// (39/62 → 36/56) — the rise was the steps of the strokes before it,
  /// in [upMicros]' window. Kept apart, one run answers it.
  static List<int> get newestStrokeUpMicros => List.unmodifiable(_strokeUps);
  static final _strokeUps = TheNewest<int>(strokeStepsKept);

  /// Which stroke is the newest ([pressed]): a step's frame up after the
  /// next press is not that one's.
  static int _stroke = 0;

  /// How long from each of the newest strokes' press to the frame that
  /// showed its first step being up, in microseconds, oldest first.
  static List<int> get firstUpMicros => List.unmodifiable(_firstUps);
  static final _firstUps = TheNewest<int>(strokesKept);

  /// The newest stroke's first step; null till one went out.
  static FirstStep? get firstStep => _firstStep;
  static FirstStep? _firstStep;

  /// The newest stroke's landing; null till one landed.
  static Landing? get landing => _landing;
  static Landing? _landing;

  static final Stopwatch _clock = Stopwatch()..start();

  /// The clock the steps are timed by, in microseconds — a test's own
  /// where it says one.
  @visibleForTesting
  static int Function()? debugMicros;

  static int _micros() => debugMicros?.call() ?? _clock.elapsedMicroseconds;

  /// When the first dab of the step to come was queued ([_micros]) — none
  /// where none waits.
  static int? _firstQueuedAt;

  /// When the stroke whose first step is to come was pressed ([_micros]),
  /// and when, after that, its press was handled — none where no first
  /// step is to come.
  static int? _pressedAt;
  static int? _armedAt;

  /// When the pen lifted from the stroke whose landing is to come
  /// ([_micros]) — none where none is.
  static int? _liftedAt;

  /// A stroke was pressed: its first step is told from here ([firstStep]).
  static void pressed() {
    StrokeByTheSpan.pressed();
    if (!MeasurementMode.debugWindow.value) {
      return;
    }
    _pressedAt = _micros();
    _armedAt = null;
    _stroke += 1;
    _strokeUps.clear();
  }

  /// The press of the stroke [pressed] told was handled: the stroke is
  /// armed, its first dabs out or waited for.
  static void armed() {
    if (_pressedAt == null) {
      return;
    }
    _armedAt = _micros();
  }

  /// The stroke took a pen sample.
  static void sampled() => StrokeByTheSpan.did(StrokeDid.points);

  /// A step was held for a frame of the canvas's pictures being drawn.
  static void held() => StrokeByTheSpan.did(StrokeDid.held);

  /// A dab was queued for the stroke's next step.
  static void queued() {
    StrokeByTheSpan.did(StrokeDid.queued);
    StrokeTimes.queued();
    if (!MeasurementMode.debugWindow.value) {
      return;
    }
    _firstQueuedAt ??= _micros();
  }

  /// A step of [dabs] went out, shown by a frame of the pictures going up
  /// [together] — or of none where null, by the frame this one paints.
  static void stepped(int dabs, {required PicturesUpTogether? together}) {
    StrokeByTheSpan.did(StrokeDid.steps);
    StrokeTimes.stepped();
    final first = _firstQueuedAt;
    _firstQueuedAt = null;
    if (!MeasurementMode.debugWindow.value) {
      return;
    }
    _stepsCounted += 1;
    _dabsCounted += dabs;
    _dabs.add(dabs);
    if (first == null) {
      return;
    }
    final out = _micros();
    final stroke = _stroke;
    _held.add(out - first);
    final pressedAt = _pressedAt;
    _pressedAt = null;
    if (pressedAt == null) {
      _afterItsFrame(together, (_, _) => _keepUp(stroke, _micros() - first));
      return;
    }
    final step = (
      armed: (_armedAt ?? out) - pressedAt,
      dab: first - pressedAt,
      held: out - first,
      behind: EngineBehind.now,
    );
    _firstStep = (
      armed: step.armed,
      dab: step.dab,
      held: step.held,
      built: null,
      up: null,
      behind: step.behind,
      did: null,
    );
    _afterItsFrame(together, (did, built) {
      final up = _micros();
      _keepUp(stroke, up - first);
      _firstUps.add(up - pressedAt);
      // The newest stroke's: a frame is up after the frames before it.
      _firstStep = (
        armed: step.armed,
        dab: step.dab,
        held: step.held,
        built: built - pressedAt,
        up: up - pressedAt,
        behind: step.behind,
        did: did,
      );
    });
  }

  /// The pen lifted from a stroke: its landing is told from here
  /// ([landing]).
  static void lifted() {
    StrokeByTheSpan.lifted();
    if (!MeasurementMode.debugWindow.value) {
      return;
    }
    _liftedAt = _micros();
  }

  /// The stroke the pen lifted from landed: committed, told from its lift
  /// to the frame after it being up, of the pictures going up [together]
  /// ([landing]) — or from here, where no lift was told.
  static void landed({required PicturesUpTogether? together}) {
    if (!MeasurementMode.debugWindow.value) {
      return;
    }
    final now = _micros();
    final at = _liftedAt ?? now;
    _liftedAt = null;
    final behind = EngineBehind.now;
    _landing = (
      commit: now - at,
      built: null,
      up: null,
      behind: behind,
      did: null,
    );
    // The newest landing's: a frame is up after the frames before it.
    _afterItsFrame(
      together,
      (did, built) => _landing = (
        commit: now - at,
        built: built - at,
        up: _micros() - at,
        behind: behind,
        did: did,
      ),
    );
  }

  /// [up] once the frame begun here — the one whose paint draws what went
  /// out now — is up: of the pictures going up [together], or of none where
  /// null, the frame itself. Told what that frame did ([FrameDid]) and when
  /// it was built ([_micros]) — its paint through, the pictures it asked
  /// for drawn after.
  ///
  /// ⚠️Seen beneath the window what went out is drawn by the end of this
  /// turn, and no frame of the app's is asked for by it: one waited for
  /// came whenever something else asked.
  static void _afterItsFrame(
    PicturesUpTogether? together,
    void Function(FrameDid did, int built) up,
  ) {
    final wrote = PictureWrites.counted;
    final shows = ScreenAsked.shows;
    void begun() {
      final built = _micros();
      final now = PictureWrites.counted;
      final did = (
        wrote: (
          inPlace: now.inPlace - wrote.inPlace,
          copied: now.copied - wrote.copied,
          whole: now.whole - wrote.whole,
        ),
        asked: ScreenAsked.shows == shows ? null : ScreenAsked.last,
      );
      final drawn = together?.allSeen;
      if (drawn == null) {
        up(did, built);
      } else {
        unawaited(drawn.then((_) => up(did, built)));
      }
    }

    // After the paint that draws it: the frame begun there shows it.
    void afterThePaint() =>
        SchedulerBinding.instance.addPostFrameCallback((_) => begun());
    if (together == null || !together.seenBeneath) {
      afterThePaint();
      return;
    }
    // 🚨WHICHEVER COMES FIRST, THE PAINT OR THE DRAW: a step turned back for
    // a surface is drawn between two of the app's frames, and asks for none.
    // ↩️Waited for by a frame alone, 281 of 3947 steps were told up as the
    // stroke ended, 0.2 to 0.9 s after they were (검증/메인PC 2026-12-31, a
    // Galaxy Tab: the next steps, told before them, held their ink).
    void onceShown() {
      var told = false;
      void once() {
        if (!told) {
          told = true;
          begun();
        }
      }

      SchedulerBinding.instance.addPostFrameCallback((_) => once());
      unawaited(together.theNextDrawn.then((_) => once()));
    }

    // 🚨A TURN'S END AFTER THE ONE IT IS DRAWN AT: it is told of here before
    // its dabs are laid, which ask for its draw. ↩️Looked for at the first
    // of the two, what was found was the step before — or none, and an app's
    // frame was waited for that nothing asked: 🔬검증/서피스 2026-12-30, 442
    // steps, each on the screen in 8 ms and told up after 342 at the middle.
    scheduleMicrotask(
      () => scheduleMicrotask(
        () => together.allSeen == null ? onceShown() : begun(),
      ),
    );
  }

  /// A step of [stroke]'s up [up] after its first dab: in [upMicros], and
  /// in [newestStrokeUpMicros] while [stroke] is the newest.
  static void _keepUp(int stroke, int up) {
    _up.add(up);
    if (stroke == _stroke) {
      _strokeUps.add(up);
    }
  }

  /// No step counted yet: what was counted while the statistics were last
  /// up says nothing of now.
  static void forget() {
    _stepsCounted = 0;
    _dabsCounted = 0;
    _dabs.clear();
    _held.clear();
    _up.clear();
    _strokeUps.clear();
    _firstUps.clear();
    _firstStep = null;
    _landing = null;
    _firstQueuedAt = null;
    _pressedAt = null;
    _armedAt = null;
    _liftedAt = null;
  }
}
