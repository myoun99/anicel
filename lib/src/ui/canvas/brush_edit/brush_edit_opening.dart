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

  /// Whether this contact's first segment waits for the move after its first
  /// and is filled with the arc they say the hand went along
  /// ([fillsTheFirstGapOf]).
  bool _fillsTheFirstGap = false;

  /// The press, as it was painted or as it waits — where the first
  /// segment leaves from.
  _WaitingSample? _press;

  /// The contact's first move once the opening has held it — where the first
  /// segment reaches.
  _WaitingSample? _firstMove;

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
  /// ★And the first move of a contact that fills its first segment waits
  /// for the move after it, which says the way its arc arrives along
  /// ([fillsTheFirstGapOf], F-611) — from the press, painted or held.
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

  /// Whether a contact of [kind] fills its first segment ([openingArc]):
  /// an iOS finger's, and no other.
  ///
  /// 🔬F-611: UIKit makes no sample of a finger for the first 21–29 ms after
  /// its press — none in the coalesced history the pen ledger reads ahead of
  /// the engine, no public API below it — so that segment was the chord of
  /// a hole, a straight line at the head of every circle.
  ///
  /// 🗣️★THE ONE PLACE THE LAW DIVIDES BY DEVICE (유저 2026-12-03, F-611-Q2
  /// 「아이폰·아이패드 손가락만」: 「대가가 크고 대상이 좁은데 비해 손해보는
  /// 대상이 너무 많음. 아이폰의 결함이니 ios에만 적용」). The fill waits one
  /// sample at every stroke's start, and a pen, a mouse or another platform
  /// whose samples come from the press on would pay that for a shape it
  /// already has. ⛔Against 「전플랫폼 최대한 통일」 (유저 2026-11-24) by the
  /// user's own word: the arc and its laying are one code, and only who
  /// gets it is asked here.
  static bool fillsTheFirstGapOf(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.touch &&
      defaultTargetPlatform == TargetPlatform.iOS;

  /// A contact begins with what its press [read], filling its first segment
  /// or not ([fillsTheFirstGapOf]).
  void startContact(
    ({bool pressure, bool speed}) read, {
    required bool fillsTheFirstGap,
  }) {
    _pressureUnread = !read.pressure;
    _speedMeasured = read.speed;
    _pressDirection = null;
    _fillsTheFirstGap = fillsTheFirstGap;
    _press = null;
    _firstMove = null;
  }

  /// The press, taken [at] at [position]: [paintPress] now — or held, when
  /// the stroke's brush reads an input the press has not read.
  void press(
    void Function() paintPress, {
    required Duration at,
    required CanvasPoint position,
  }) {
    final press = _press = _waitingSample(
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
    final isFirstMove = _firstMove == null;
    final fills = _fillsTheFirstGap && isFirstMove && press != null;
    // An opening that waited for nothing else waits from its press for the
    // move after its first: the press was painted, the first segment not.
    final inTime = press != null && at - press.at <= _patience;
    final held =
        waiting ??
        (fills && inTime ? _waiting = (since: press.at, samples: []) : null);
    if (held == null) {
      if (fills) {
        _state._pressure.noteArc('late');
      }
      return false;
    }
    final sample = _waitingSample(paint, at, penPosition, opens: opens);
    if (isFirstMove) {
      _firstMove = sample;
    }
    // In the list first: the sample that brought the reading is owed a
    // correction like the ones it fills.
    held.samples.add(sample);
    if ((_awaitsAReading || _awaitsACorrection || _awaitsTheNextMove) &&
        at - held.since <= _patience) {
      return true;
    }
    held.samples.removeLast();
    _paintWaiting(next: penPosition);
    return false;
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

  /// Whether the first segment still waits for the move after the first —
  /// the way the hand went next, which its arc arrives along.
  bool get _awaitsTheNextMove =>
      _fillsTheFirstGap && identical(_waiting!.samples.last, _firstMove);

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
    _state._pressure.noteOpened(
      waited: samples.last.at - since,
      held: samples.length,
      fixed: fixed,
    );
    final arc = _arcOfTheFirstGap(samples, next: next);
    _noteTheArc(samples, arc, next: next);
    if (arc != null) {
      // The line sets off along the arc, so the press is drawn that way.
      _pressDirection =
          strokeDirectionDegrees(from: arc[0], to: arc[1]) ?? _pressDirection;
    }
    for (final sample in samples) {
      if (arc != null && identical(sample, _firstMove)) {
        _fillTheFirstGap(arc);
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
  }

  /// The arc the first segment is filled with ([openingArc]) — null for a
  /// contact that does not fill it, while its first move is not among
  /// [samples], or with no move after it to say the way.
  List<CanvasPoint>? _arcOfTheFirstGap(
    List<_WaitingSample> samples, {
    required CanvasPoint? next,
  }) {
    final press = _press;
    final firstMove = _firstMove;
    if (!_fillsTheFirstGap || press == null || firstMove == null) {
      return null;
    }
    final at = samples.indexOf(firstMove);
    final after = at < 0
        ? null
        : at + 1 < samples.length
        ? samples[at + 1].position
        : next;
    return after == null
        ? null
        : openingArc(
            press: press.position,
            firstMove: firstMove.position,
            next: after,
          );
  }

  /// Says on the `path` line what came of the first segment's arc, where
  /// this paint decides it — the first move among [samples] (F-611 again,
  /// 12-13: whether a phone's stroke took the arc, said by the phone).
  void _noteTheArc(
    List<_WaitingSample> samples,
    List<CanvasPoint>? arc, {
    required CanvasPoint? next,
  }) {
    final press = _press;
    final firstMove = _firstMove;
    if (!_fillsTheFirstGap || press == null || firstMove == null) {
      return;
    }
    final at = samples.indexOf(firstMove);
    final String said;
    if (at < 0) {
      // Painted after a wait that ran out without it: past the patience.
      said = 'late';
    } else if (arc != null) {
      final bend = laidBezier(arc)
          .map(
            (point) =>
                point.distanceToSegment(press.position, firstMove.position),
          )
          .fold(0.0, math.max);
      said = 'filled/${bend.toStringAsFixed(1)}px';
    } else {
      said = at + 1 < samples.length || next != null ? 'straight' : 'lift';
    }
    _state._pressure.noteArc(said);
  }

  /// Lays the points of [arc] short of the first move, as samples taken in
  /// the hole between the press and it: each at its share of the way in time
  /// and in what the pen read, the curve's parameter for the share — as the
  /// post-correction reads its curve's ([laidBezier]).
  void _fillTheFirstGap(List<CanvasPoint> arc) {
    final press = _press!;
    final firstMove = _firstMove!;
    final laid = laidBezier(arc);
    final steps = laid.length;
    final span = firstMove.at - press.at;
    for (var step = 1; step < steps; step += 1) {
      final share = step / steps;
      _state._stroke.paintReading(
        readingsBetween(press.readings, firstMove.readings, share),
        () => _state._stroke.paintSampleAt(
          laid[step - 1],
          at: press.at + span * share,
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
