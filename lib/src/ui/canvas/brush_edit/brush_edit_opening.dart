part of '../interactive_brush_edit_canvas_view.dart';

/// THE OPENING of a stroke — what its contact has read so far, and the
/// samples it holds until it has read what its brush draws with — as its
/// own object.
///
/// 🚨A collaborator carved out of [_BrushEditStroke] (2026-09-27): the wait
/// (H43) took that class past the six hundred lines the clean-code ratchet
/// holds, and it is one job the stroke only asks two things of — whether
/// to hold a sample, and which way the stroke set off. It reaches the
/// State through `_state`, as the stroke does.
class _BrushEditOpening {
  _BrushEditOpening(this._state);

  final _InteractiveBrushEditCanvasViewState _state;

  /// Whether this contact has not read a pressure yet — what
  /// [_BrushEditPressure.noteSample] is told as `opening`.
  bool _pressureUnread = false;

  /// Whether this contact has measured a speed yet. A press never has:
  /// speed takes two readings.
  bool _speedMeasured = false;

  /// The direction the stroke set off in, once a move has left the press —
  /// what the press is drawn with when its brush turns on direction
  /// ([BrushStrokeDynamics.readsDirection]). Like speed, a press has none of
  /// its own.
  double? _pressDirection;

  /// Whether this contact's opening holds what may be a gap the device
  /// measured nothing in, and lays it along the curve the points around it
  /// say the hand went along ([fillsItsGapsOf]).
  bool _fillsItsGaps = false;

  /// The press, as it was painted or as it waits — where the first
  /// segment leaves from.
  _WaitingSample? _press;

  /// The contact's first move once the opening has held it — where the first
  /// segment reaches.
  _WaitingSample? _firstMove;

  /// Where the next gap of a contact that fills them leaves from: the
  /// press, then each point the device measured past a gap ([_gap]).
  _WaitingSample? _gapFrom;

  /// The way the line leaves [_gapFrom] — the way the gap before it arrived
  /// there; null at the press, which has no way of its own ([gapCurve]).
  StrokeWay? _leaving;

  /// The samples held since [_gapFrom], the oldest first, while the device
  /// may not have measured them: the first move — the hole UIKit leaves
  /// after a press —, and then any run it drew straight ([runsStraight]).
  /// The last is the point it measured, the ones before it the run's.
  ///
  /// 🗣️F-611 again (유저 2026-12-13, build 1109): the arc filled the first
  /// gap alone (12-03), and the runs past it opened every stroke straight.
  final List<_WaitingSample> _gap = [];

  /// How many gaps the opening laid along a curve, how many of them were a
  /// run of the device's, the longest run, and the most any bent off its
  /// chord — the `arc` the `path` line says.
  ({int laid, int runs, Duration longest, double bend}) _gapsLaid = _noGaps;

  static const _noGaps = (laid: 0, runs: 0, longest: Duration.zero, bend: 0.0);

  /// What a rounding of the device's may move a point, in canvas pixels:
  /// half a logical pixel of the view the contact began in — a pixel and a
  /// half of an iPhone's screen, one of an iPad's ([runsStraight]).
  double _quantum = 0;

  /// The most samples a run is held for: twice the four or five 🔬build 1109
  /// drew between two points it measured, so a hand's line that runs
  /// straight is not held through the opening's whole patience.
  static const int _longestRun = 10;

  /// The samples a stroke took before its first READINGS, in the order
  /// they came, each with what it will paint — null while nothing waits.
  ///
  /// 🚨★★★H43 (유저 2026-09-26, iPad: 「필압있는 브러시 쓸때 첫 펜다운한
  /// 부분? 만 입력한 필압보다 센게나와. 최대치가 나오는거같기도하고」). The
  /// first samples of a contact can carry a value the device has not
  /// measured yet ([_BrushEditPressure.pressureOf]), and the stroke painted
  /// it: UIKit's estimate on an iPad, a hovering packet under Wintab.
  ///
  /// ★THE STROKE WAITS FOR THE FIRST READING OF EVERY INPUT ITS BRUSH
  /// READS, and each sample that waited without one is painted with it —
  /// the nearest measurement there is, exactly as a sample that cannot
  /// measure speed keeps the last one that could. The wait is the few
  /// samples it takes the device to catch up; nothing is on screen until
  /// then. 🗣️Speed is the same law (유저 2026-09-27, `opening-dab-speed-Q1`:
  /// 「첫 이동의 속도로 — 필압과 같은 법」): a press has no move behind it,
  /// so a brush that reads speed paints its press at the first move's.
  ///
  /// ⚠️That pairs one sample's lean with another sample's pressure — what
  /// [_BrushEditPressure.noteSample] is one call to prevent — and it does
  /// so knowingly: those samples carry no pressure of their own, and the
  /// nearest measurement is closer to the hand than the stand-in the
  /// device put there.
  ///
  /// 🚨★AND THE OPENING WAITS FOR ITS OWN FORCE (유저 2026-11-01,
  /// a-light-press-opens-with-heavy-dabs: 「엄청나게 약하게 스트로크 시작해도
  /// 필압강하게 3개dab정도가 찍힘」). 🔬Build 1086, a second of a weak stroke:
  /// `ledger meas=1 est=75 fin=0 upd=73 rep=3` — UIKit does correct its
  /// estimates. The first force past the stand-in is one of them, on its way
  /// down from it, and the press and its repeats took it. So the opening waits
  /// for the correction of its last sample ([_awaitsACorrection]), and each of
  /// the samples up to that one ([_WaitingSample.opens]) is painted with its
  /// own — one that has none, as the press, with the nearest after it.
  /// ⚠️The price is the first dab that much later: the inspector's `opened`
  /// line says how much. A pen with no corrections to send pays nothing.
  ///
  /// ⛔NOT 「paint the stand-in and repaint when the reading comes」 — what
  /// is shown once is seen ([[no-optimistic-commit-then-revert]]).
  ///
  /// Only an input the brush's curves READ is waited for: any other changes
  /// nothing it draws.
  ///
  /// ★And the samples of an opening that fills its gaps wait while they may
  /// be one ([_gap]) for the move after, which says the way its curve
  /// arrives along ([fillsItsGapsOf], F-611) — from the press, painted or
  /// held.
  ({Duration since, List<_WaitingSample> samples})? _waiting;

  /// How long a stroke waits for its first reading, for the corrections
  /// of its opening and for the move after an iOS finger's first, before it
  /// takes the device's word.
  ///
  /// The longest wait on record is UIKit's: seven coalesced samples at
  /// 240 Hz, 29 ms (Apple Developer Forums 96700) — and on the user's iPad
  /// the stand-in held for the press and three moves (2026-09-27), which is
  /// 25 ms of events at 120 Hz but up to 67 ms if they arrive at 60 Hz.
  /// A pen that never measures — one without a force sensor may repeat its
  /// stand-in for good — would otherwise hold its whole stroke off screen
  /// until it lifted; past this bound it paints what it reports, as it
  /// always did. Only such a pen ever pays all of it. 🔬How late UIKit's
  /// corrections come: build 1087's one weak stroke had samples up to about
  /// 69 ms corrected when the wait ended near 103 ms, so about 30 ms behind
  /// the sample then; one report says ~50 ms. ⚠️Whether the first of a stroke
  /// comes that soon is not measured.
  static const Duration _patience = Duration(milliseconds: 100);

  /// Whether this contact has not read a pressure yet.
  bool get pressureUnread => _pressureUnread;

  /// Which way the stroke set off, or null until a move has said so.
  double? get pressDirection => _pressDirection;

  /// Whether a contact of [kind] fills the gaps of its opening the device
  /// measured nothing in ([gapCurve]): an iOS finger's, and no other.
  ///
  /// 🔬F-611: UIKit makes no sample of a finger for the first 21–29 ms after
  /// its press — none in the coalesced history the pen ledger reads ahead of
  /// the engine, no public API below it — so that segment was the chord of
  /// a hole, a straight line at the head of every circle; and past it (12-13,
  /// build 1109) runs it drew straight between points it measured some
  /// 16–20 ms apart ([runsStraight]).
  ///
  /// 🗣️★THE ONE PLACE THE LAW DIVIDES BY DEVICE (유저 2026-12-03, F-611-Q2
  /// 「아이폰·아이패드 손가락만」: 「대가가 크고 대상이 좁은데 비해 손해보는
  /// 대상이 너무 많음. 아이폰의 결함이니 ios에만 적용」). The fill waits one
  /// sample at every stroke's start, and a pen, a mouse or another platform
  /// whose samples come from the press on would pay that for a shape it
  /// already has. ⛔Against 「전플랫폼 최대한 통일」 (유저 2026-11-24) by the
  /// user's own word: the arc and its laying are one code, and only who
  /// gets it is asked here. Past the first gap the opening holds each of
  /// its samples a sample long, and a run till the step that leaves it.
  static bool fillsItsGapsOf(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.touch &&
      defaultTargetPlatform == TargetPlatform.iOS;

  /// A contact begins with what its press [read], filling its opening's
  /// gaps or not ([fillsItsGapsOf]).
  void startContact(
    ({bool pressure, bool speed}) read, {
    required bool fillsItsGaps,
  }) {
    _pressureUnread = !read.pressure;
    _speedMeasured = read.speed;
    _pressDirection = null;
    _fillsItsGaps = fillsItsGaps;
    _press = null;
    _firstMove = null;
    _gapFrom = null;
    _leaving = null;
    _gap.clear();
    _gapsLaid = _noGaps;
    if (fillsItsGaps) {
      final origin = _state._canvasPositionFromLocal(Offset.zero);
      _quantum =
          _state._canvasPositionFromLocal(const Offset(0.5, 0)).distanceTo(
            origin,
          );
    }
  }

  /// The press, taken [at] at [position]: [paintPress] now — or held, when
  /// the stroke's brush reads an input the press has not read.
  void press(
    void Function() paintPress, {
    required Duration at,
    required CanvasPoint position,
  }) {
    final press = _press = _gapFrom = _waitingSample(
      paintPress,
      at,
      position,
      opens: true,
    );
    if (_awaitsAReading) {
      _waiting = (since: at, samples: [press]);
      return;
    }
    paintPress();
  }

  /// Whether the sample taken [at] at [penPosition] — which [read] what
  /// [_BrushEditPressure.noteSample] answered — is HELD with the others
  /// until the readings come. When the stroke stops waiting, what waited is
  /// painted first, and the caller paints this one ([paint]).
  bool holds(
    void Function() paint, {
    required CanvasPoint penPosition,
    required Duration at,
    required ({bool pressure, bool speed}) read,
  }) {
    final waiting = _waiting;
    final opens = _pressureUnread;
    if (waiting != null) {
      // Only what the brush reads is filled: what it does not read stays as
      // the device reported it, exactly as in a stroke that never waited.
      _fillWaiting(
        pressure:
            read.pressure &&
            _pressureUnread &&
            _reads(BrushInputSource.pressure),
        speed:
            read.speed && !_speedMeasured && _reads(BrushInputSource.speed),
      );
      // The first move that leaves the press says which way the stroke set
      // off — the direction its opening segment is drawn along.
      // From the press, which a wait for the move after the first holds
      // no longer.
      _pressDirection ??= strokeDirectionDegrees(
        from: _press!.position,
        to: penPosition,
      );
    }
    if (read.pressure) {
      _pressureUnread = false;
    }
    if (read.speed) {
      _speedMeasured = true;
    }
    final press = _press;
    final gapFrom = _gapFrom;
    final isFirstMove = _firstMove == null;
    // A contact that fills its gaps holds what may be one while its
    // opening lasts: from its press, the move after its first, and every
    // run of steps the device did not measure.
    final fills =
        _fillsItsGaps &&
        press != null &&
        gapFrom != null &&
        at - press.at <= _patience;
    if (_fillsItsGaps && isFirstMove && press != null && !fills) {
      _state._pressure.noteArc('late');
    }
    final held =
        waiting ?? (fills ? _waiting = (since: press.at, samples: []) : null);
    if (held == null) {
      return false;
    }
    final sample = _waitingSample(paint, at, penPosition, opens: opens);
    if (isFirstMove) {
      _firstMove = sample;
    }
    if (fills) {
      _gap.add(sample);
    }
    // In the list first: the sample that brought the reading is owed a
    // correction like the ones it fills.
    held.samples.add(sample);
    if (((_awaitsAReading || _awaitsACorrection) &&
            at - held.since <= _patience) ||
        (fills && _awaitsTheGap)) {
      return true;
    }
    held.samples.removeLast();
    _gap.remove(sample);
    _paintWaiting(next: penPosition);
    if (!fills) {
      return false;
    }
    // The sample that ended the gap begins the next.
    _waiting = (since: press!.at, samples: [sample]);
    _gap.add(sample);
    return true;
  }

  /// The contact ended before its first readings: what waited lands with
  /// what the device reported — a tap too short for the device to measure
  /// still leaves its dot.
  void stopWaiting() {
    if (_waiting != null) {
      _paintWaiting();
    }
  }

  /// Drops whatever waits, unpainted — the stroke's teardown.
  void clear() {
    _waiting = null;
    _press = null;
    _firstMove = null;
    _gapFrom = null;
    _leaving = null;
    _gap.clear();
  }

  /// Whether an input this stroke's brush reads has not been read yet in
  /// this contact — its pressure or speed, or, for a brush that turns on
  /// the stroke's direction, which way it set off.
  ///
  /// ↩️The lean waited here too, while UIKit's estimate of it counted as no
  /// reading. Build 1065 showed nearly every Pencil sample estimated: every
  /// sample's lean is read now ([penLeanOf]), so a contact
  /// has read it from its press and there is nothing to wait for.
  bool get _awaitsAReading =>
      (_pressureUnread && _reads(BrushInputSource.pressure)) ||
      (!_speedMeasured && _reads(BrushInputSource.speed)) ||
      (_pressDirection == null &&
          ((_state._strokeDynamics?.readsDirection ?? false) ||
              (_state._secondStroke?.readsDirection ?? false)));

  /// Whether the opening's last sample is still owed the force UIKit will
  /// send after the fact — by a brush that draws with it.
  ///
  /// 🚨THE LAST ONE, NOT EVERY ONE (유저 2026-11-02: 「시작지연은
  /// 줄일수있으면 줄이고싶어」). ↩️It asked of every sample of the opening,
  /// and the press is one. 🔬Build 1087, a weak stroke: `opened 95ms held=12
  /// own=8` · `state e e e` · `fixed - .00 .01` · `est=100 upd=99`: UIKit
  /// calls the press an estimate it will correct and never does, so every
  /// opening ran to the patience, and the fixture had the press measured.
  /// ⚠️Build 1086 lost a second one (`est=75 upd=73`), so naming the press is
  /// not enough: past the last sample's correction nothing is worth waiting
  /// for. One that came late or never takes the nearest after it
  /// ([_takeRecordedPressures]).
  ///
  /// 🚨AN OPENING NONE OF WHOSE SAMPLES WAITS IS OWED NOTHING (유저
  /// 2026-12-11, build 1108 iPhone: 「손가락묘화할때 … 처음 펜다운한곳만 점
  /// 찍히고 그릴때 스트로크 안보여. 펜업해야 생겨」). An iOS finger's press
  /// that read all its brush draws with is painted as it comes, and its
  /// first move then waits for the next ([_awaitsTheNextMove]) with no sample
  /// of the opening among those held. ↩️This asked for the last of them
  /// unconditionally, threw at every move of such a contact with a brush
  /// that reads pressure, and the stroke stayed held till the lift.
  bool get _awaitsACorrection {
    if (!_reads(BrushInputSource.pressure)) {
      return false;
    }
    final held = _waiting!.samples;
    for (var at = held.length - 1; at >= 0; at -= 1) {
      if (held[at].opens) {
        return _state._pressure.awaitsCorrection(held[at].at);
      }
    }
    return false;
  }

  /// Whether the gap held still waits: for the move after its first sample,
  /// the way the hand went on, or while it runs straight ([runsStraight]) —
  /// toward a point the device has not handed yet.
  bool get _awaitsTheGap {
    final count = _gap.length;
    return count == 1 ||
        count > 1 &&
            count <= _longestRun &&
            runsStraight(
              _gapFrom!.position,
              [for (final sample in _gap.take(count - 1)) sample.position],
              _gap.last.position,
              quantum: _quantum,
            );
  }

  /// Whether this stroke's brush reads [source] at all.
  bool _reads(BrushInputSource source) =>
      (_state._activeStrokeInputSettings ?? _state.widget.inputSettings())
          .shape
          .reads(source);

  /// The FIRST reading of an input stands for every sample that waited
  /// without one — the sample just noted brought it, so it is what the
  /// stroke holds now.
  void _fillWaiting({required bool pressure, required bool speed}) {
    final now = _state._readings;
    for (final sample in _waiting!.samples) {
      if (pressure) {
        sample.readings = sample.readings.withPressure(now.pressure);
      }
      if (speed) {
        sample.readings = sample.readings.withSpeed(now.speed);
      }
    }
  }

  /// Paints every sample that waited, each with its own lean and twist and the
  /// pressure and speed it waited for ([_WaitingSample]), and leaves the
  /// current readings as they were.
  ///
  /// ★A sample the platform has since MEASURED is painted with that — its
  /// own force, the one UIKit sends after the fact — not the first reading
  /// that stood in for it ([_BrushEditPressure.recordedPressure]).
  ///
  /// The first segment of a contact that fills it is laid along its arc
  /// before the first move is painted, when a move after it says the way —
  /// one of those that waited, or the sample that ended the wait ([next]);
  /// with none (a lift), it stays the straight line the device reported.
  void _paintWaiting({CanvasPoint? next}) {
    final (:since, :samples) = _waiting!;
    _waiting = null;
    final fixed = _takeRecordedPressures(samples);
    if (identical(_gapFrom, _press)) {
      // The opening's own wait; the gaps past it say theirs on `arc`.
      _state._pressure.noteOpened(
        waited: samples.last.at - since,
        held: samples.length,
        fixed: fixed,
      );
    }
    final from = _gapFrom;
    final gap = _layingOfTheGap(next: next);
    _noteTheArcs(gap, next: next);
    final arc = gap?.curve.arc;
    if (arc != null && identical(from, _press)) {
      // The line sets off along the arc, so the press is drawn that way.
      _pressDirection =
          strokeDirectionDegrees(from: arc[0], to: arc[1]) ?? _pressDirection;
    }
    for (final sample in samples) {
      if (gap != null && gap.run.contains(sample)) {
        // A point the device drew toward the one it measured: the curve
        // stands for it.
        continue;
      }
      if (arc != null && identical(sample, gap!.end)) {
        _fillTheGap(arc, from: from!, to: sample);
      }
      final own = sample.readings;
      final lean = own.lean;
      _state._stroke.paintReading(
        own.withLean(
          lean == null
              ? null
              : recordedPenLean(sample.at, lean.azimuthDegrees) ?? lean,
        ),
        sample.paint,
      );
    }
    _passTheGap(gap);
  }

  /// The curve the gap held is laid along ([gapCurve]), the point the device
  /// measured at its end, and the run it stands for — null where it is laid
  /// as the device reported it: a contact that does not fill its gaps, a
  /// lift before the way on is known, no curve there, or, past the first
  /// gap, a step the device measured.
  _GapLaying? _layingOfTheGap({required CanvasPoint? next}) {
    final from = _gapFrom;
    if (!_fillsItsGaps || from == null || _gap.isEmpty || next == null) {
      return null;
    }
    final end = _gap.last;
    final run = _gap.sublist(0, _gap.length - 1);
    if (run.isEmpty && !identical(from, _press)) {
      return null;
    }
    final curve = gapCurve(
      from: from.position,
      to: end.position,
      next: next,
      leaving: _leaving,
      before: run.isEmpty ? null : run.last.position,
    );
    return curve == null ? null : (curve: curve, end: end, run: run);
  }

  /// The next gap leaves from the end of the one just painted, the way the
  /// line arrived there.
  void _passTheGap(_GapLaying? laid) {
    final count = _gap.length;
    if (count == 0) {
      return;
    }
    final end = _gap.last;
    final before = count > 1 ? _gap[count - 2] : _gapFrom!;
    _leaving = laid?.curve.arriving ?? _wayOf(before.position, end.position);
    _gapFrom = end;
    _gap.clear();
  }

  static StrokeWay? _wayOf(CanvasPoint from, CanvasPoint to) {
    final length = from.distanceTo(to);
    return length == 0
        ? null
        : (x: (to.x - from.x) / length, y: (to.y - from.y) / length);
  }

  /// Says on the `path` line what came of the gaps' curves where a paint
  /// decides one (F-611 again, 12-13: whether a phone's stroke took them,
  /// said by the phone): how many were laid along a curve, how many of
  /// those were a run of the device's and the longest run, and the most one
  /// bent off its chord — or, of the first gap, why it went straight.
  void _noteTheArcs(_GapLaying? laid, {required CanvasPoint? next}) {
    final from = _gapFrom;
    if (!_fillsItsGaps || from == null || _gap.isEmpty) {
      return;
    }
    if (laid != null) {
      final bend = laidBezier(laid.curve.arc)
          .map(
            (point) =>
                point.distanceToSegment(from.position, laid.end.position),
          )
          .fold(0.0, math.max);
      final span = laid.end.at - from.at;
      final before = _gapsLaid;
      _gapsLaid = (
        laid: before.laid + 1,
        runs: before.runs + (laid.run.isEmpty ? 0 : 1),
        longest: laid.run.isEmpty || span <= before.longest
            ? before.longest
            : span,
        bend: math.max(before.bend, bend),
      );
    }
    final (laid: count, :runs, :longest, :bend) = _gapsLaid;
    if (count > 0) {
      _state._pressure.noteArc(
        'filled/${bend.toStringAsFixed(1)}px gaps=$count '
        'runs=$runs/${longest.inMilliseconds}ms',
      );
    } else if (identical(from, _press)) {
      _state._pressure.noteArc(next != null ? 'straight' : 'lift');
    }
  }

  /// Lays the points of [arc] short of [to], as samples taken in the gap
  /// between [from] and it: each at its share of the way in time and in what
  /// the pen read, the curve's parameter for the share — as the
  /// post-correction reads its curve's ([laidBezier]).
  void _fillTheGap(
    List<CanvasPoint> arc, {
    required _WaitingSample from,
    required _WaitingSample to,
  }) {
    final laid = laidBezier(arc);
    final steps = laid.length;
    final span = to.at - from.at;
    for (var step = 1; step < steps; step += 1) {
      final share = step / steps;
      _state._stroke.paintReading(
        readingsBetween(from.readings, to.readings, share),
        () => _state._stroke.paintSampleAt(
          laid[step - 1],
          at: from.at + span * share,
        ),
      );
    }
  }

  /// Each of [samples] takes the force the platform has recorded for it, and
  /// one of the opening with none takes the nearest recorded after it —
  /// the press, whose own record is the stand-in. Answers how many had their
  /// own.
  int _takeRecordedPressures(List<_WaitingSample> samples) {
    var fixed = 0;
    double? nearest;
    for (final sample in samples.reversed) {
      final recorded = _state._pressure.recordedPressure(sample.at);
      if (recorded != null) {
        fixed += 1;
        nearest = recorded;
      }
      if (recorded != null || sample.opens) {
        sample.readings = sample.readings.withPressure(
          nearest ?? sample.readings.pressure,
        );
      }
    }
    return fixed;
  }

  /// The sample just noted, stamped [at] at [position], as it waits.
  _WaitingSample _waitingSample(
    void Function() paint,
    Duration at,
    CanvasPoint position, {
    required bool opens,
  }) => _WaitingSample(
    at: at,
    position: position,
    opens: opens,
    readings: _state._readings,
    paint: paint,
  );
}

/// One sample a stroke holds while it waits for its first readings
/// ([_BrushEditOpening._waiting]): its own lean and twist and what it paints,
/// and the pressure and speed it will be painted with — its own, the first
/// reading that came after it ([_BrushEditOpening._fillWaiting]), or, when
/// none came, what the device reported in the reading's place.
class _WaitingSample {
  _WaitingSample({
    required this.at,
    required this.position,
    required this.opens,
    required this.readings,
    required this.paint,
  });

  /// When the sample was taken — the key its platform record is under.
  final Duration at;

  /// Where the pen was, before any smoothing: the press's is where the
  /// stroke's direction is measured from.
  final CanvasPoint position;

  /// Whether it is of the contact's OPENING: taken before it read a pressure,
  /// or the sample that first did. What such a sample reported is the
  /// stand-in or the estimate coming down from it, so it takes its own
  /// correction, or the nearest after it, and the opening waits for the last
  /// of them ([_BrushEditOpening._awaitsACorrection]). A sample after those
  /// keeps its own estimate if none has come.
  final bool opens;

  /// What the sample read, whole — its pressure and speed filled in as the
  /// first readings come ([_BrushEditOpening._fillWaiting]).
  PenReadings readings;
  final void Function() paint;
}

/// The curve a gap the opening held is laid along, the sample the device
/// measured at its end, and the run of samples the curve stands for.
typedef _GapLaying = ({
  GapCurve curve,
  _WaitingSample end,
  List<_WaitingSample> run,
});
