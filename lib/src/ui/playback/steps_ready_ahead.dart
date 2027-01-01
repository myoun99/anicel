part of 'frame_picture_view.dart';

/// 🚨THE STEPS OF THE FRAME A PEN IS ON, RUN BEFORE IT IS DOWN: a canvas that
/// came to rest on a frame whose picture was made ahead has its steps run
/// there ([EngineStackScreen.runWhatItReads]), so that the first stroke's
/// first write runs them round its dabs alone, as the second's does
/// (`FxPluginStages._lastOfThePensFrame`).
///
/// 🗣️유저 2026-12-30: 「렌즈블러건 레이어에서 그으니까 좀 느리긴하네.
/// 일반스트로크에 비해서」. 🔬검증/맥 2027-01-01 (card a-stroke-on-a-lens-
/// frame-just-stepped-to-waits-for-its-picture), a tamaboke of 60 on a
/// MacBook Neo: a stroke in place is seen 71 ms after the pen, the first one
/// on a frame stepped to 394 ms — as long after three seconds' rest as after
/// 0.2 s, for nothing ran meanwhile.
///
/// ⛔ONCE IT RESTS ([_rest]), and given up the moment the frame is left: a
/// hand that steps through frames starts none, nor does a run.
/// ⛔ONE FRAME'S, let go of as it is left (🗣️유저 2026-10-27, Q3 = c: 「편집
/// 중인 프레임의 위 폴더만」): a lens's picture at 4K is 30 to 150 MB.
final class _StepsReadyAhead {
  _StepsReadyAhead(this._ask);

  /// Asks for the steps to be run, once the frame has rested.
  final void Function() _ask;

  Timer? _resting;
  GpuGivenUp? _running;
  Completer<void>? _left;

  /// The sources what was run ahead is kept on.
  final List<Object> _keptOn = [];

  /// Whether the frame has rested and its steps are still to be run.
  bool get isDue => _due;
  bool _due = false;

  /// How long a frame is stood on before its steps are run: longer than a
  /// key held down steps, or a playhead dragged, from one to the next.
  static const Duration _rest = Duration(milliseconds: 100);

  /// A frame that waits for its steps came to stand.
  void stands() {
    leave();
    _resting = Timer(_rest, () {
      _due = true;
      _ask();
    });
  }

  /// A write is asked for, and runs them itself: none is run ahead of it from
  /// here, and the run on its way is given up — what steps of it are through
  /// stay for the write.
  ///
  /// ⛔NOT WAITED FOR, HOWEVER NEAR ITS END: the write runs what it needs
  /// behind it. 🔬검증/맥 2027-01-02, waited for, on a MacBook Neo, a tamaboke
  /// of 60 drawn on 0.15 and 0.4 s behind the step was seen 540 and 488 ms
  /// after the pen — 422 and 382 with nothing run ahead —, and one of 436,
  /// every write of which runs it whole, past 2.7 s for 0.9.
  void writes() {
    _resting?.cancel();
    _due = false;
    _running?.giveUp();
  }

  /// Runs what is [isDue] by [run] — and ends as the frame is left, whatever
  /// [run] waits for still: a frame come to has its first write go in behind
  /// no kernel, nor plug-in, that the one before it waits to be compiled
  /// (read, 2027-01-01). Why it would not run is the write's to say that
  /// needs it.
  Future<void> run(
    Future<void> Function(GpuGivenUp givenUp, void Function(Object) keeps) run,
  ) async {
    _due = false;
    final running = _running = GpuGivenUp(isAhead: true);
    final left = _left = Completer<void>();
    try {
      await Future.any([
        left.future,
        run(running, (source) {
          if (identical(_running, running)) {
            _keptOn.add(source);
          } else {
            FxPluginStages.letGoOf(source);
          }
        }),
      ]);
    } on Object {
      // Nothing is shown of it.
    } finally {
      if (identical(_running, running)) {
        _running = null;
      }
    }
  }

  /// The frame is left, or its view gone.
  void leave() {
    writes();
    _running = null;
    if (_left case final left? when !left.isCompleted) {
      left.complete();
    }
    _keptOn
      ..forEach(FxPluginStages.letGoOf)
      ..clear();
  }
}
