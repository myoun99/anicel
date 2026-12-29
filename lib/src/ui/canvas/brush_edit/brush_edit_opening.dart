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
/// ⛔FOR MEASURING ALONE, NEVER TO LAND: what an opening waited for, printed
/// as it ends, on the OS's own clock in microseconds —
///
/// SR o <press stamp> <press heard> <first force read: stamp> <heard>
///      <first ink let go by: stamp> <heard> <all let go by: stamp> <heard>
abstract final class _OpeningMarks {
  static final List<int> _at = [];
  static int _reads = 0, _firsts = 0;

  static List<int> _now(Duration at) => [
    at.inMicroseconds,
    pointerStampMicros(),
  ];

  static void press(Duration at) {
    _at
      ..clear()
      ..addAll(_now(at));
    _reads = _firsts = 0;
  }

  static void read(Duration at) {
    if (_reads++ == 0 && _at.length == 2) {
      _at.addAll(_now(at));
    }
  }

  static void first(Duration at) {
    if (_firsts++ == 0 && _at.length >= 2) {
      while (_at.length < 4) {
        _at.add(-1);
      }
      _at.addAll(_now(at));
    }
  }

  static void all(Duration at) {
    if (_at.isEmpty) {
      return;
    }
    first(at);
    // ignore: avoid_print
    print('SR o ${[..._at, ..._now(at)].join(' ')}');
    _at.clear();
  }
}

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

  /// The press, as it was painted or as it waits.
  _WaitingSample? _press;

  /// The landing of a contact that has one ([landsOf]).
  _Landing? _landing;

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
  /// ★AND EACH IS PAINTED AS ITS OWN COMES ([_paintWhatIsKnown]), not with
  /// the last one's: UIKit sends them in the order the pen moved in, so
  /// the line opens with the first of them and is what it was. ⚠️One that
  /// came after a later sample's would find its own painted already, with
  /// that sample's: as one that never comes is. 🔬검증/맥 2026-12-29,
  /// the user's own Pencil on an iPad (card
  /// a-stroke-is-timed-from-the-pens-touch-on-every-device): 41 to 52 of the
  /// 87 to 99 ms from the touch to the first ink went by between the app
  /// hearing the touch and the sample the opening ended with.
  ///
  /// ⛔NOT 「paint the stand-in and repaint when the reading comes」 — what
  /// is shown once is seen ([[no-optimistic-commit-then-revert]]).
  ///
  /// Only an input the brush's curves READ is waited for: any other changes
  /// nothing it draws.
  ///
  /// ★And the samples of a finger's landing wait, with those its arc is
  /// carried on over, for the one that says the way on from there
  /// ([_Landing], F-611) — from the press, painted or held.
  _Wait? _waiting;

  /// How long a stroke waits for its first reading and for the corrections
  /// of its opening before it takes the device's word.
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

  /// Whether samples the pen has made since the last one painted are held:
  /// the pen is not where the line was laid to, and has not come to rest.
  bool get holdsAny => _waiting != null;

  /// Which way the stroke set off, or null until a move has said so.
  double? get pressDirection => _pressDirection;

  /// Whether a contact of [kind] has a landing to be laid ([_Landing]): an
  /// iOS finger's, and no other.
  ///
  /// 🔬F-611: UIKit makes no sample of a finger for the first 21–29 ms after
  /// its press, or for some 33 ms ones that are not the hand's way — read
  /// from the coalesced history the pen ledger reads ahead of the engine, with
  /// no public API below it.
  ///
  /// 🗣️★THE ONE PLACE THE LAW DIVIDES BY DEVICE (유저 2026-12-03, F-611-Q2
  /// 「아이폰·아이패드 손가락만」: 「대가가 크고 대상이 좁은데 비해 손해보는
  /// 대상이 너무 많음. 아이폰의 결함이니 ios에만 적용」). A landing holds the
  /// line back at every stroke's start, and a pen, a mouse or another platform
  /// whose samples are the hand's from the press on would pay that for a shape
  /// it already has. ⛔Against 「전플랫폼 최대한 통일」 (유저 2026-11-24) by the
  /// user's own word: the arc and its laying are one code, and only who
  /// gets it is asked here.
  static bool landsOf(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.touch &&
      defaultTargetPlatform == TargetPlatform.iOS;

  /// A contact begins with what its press [read].
  void startContact(({bool pressure, bool speed}) read) {
    _pressureUnread = !read.pressure;
    _speedMeasured = read.speed;
    _pressDirection = null;
    _press = null;
  }

  /// The press, as it was [taken]: [paintPress] now — or held, when
  /// the stroke's brush reads an input the press has not read. It [lands] or
  /// not ([landsOf]).
  void press(
    void Function() paintPress, {
    required _Taken taken,
    required bool lands,
  }) {
    final press = _press = _waitingSample(paintPress, taken, opens: true);
    if (lands) {
      _landing = _Landing(press);
    }
    if (_awaitsAReading) {
      _waiting = _Wait(since: taken.at)..samples.add(press);
      _OpeningMarks.press(taken.at);
      return;
    }
    paintPress();
  }

  /// Whether the sample as it was [taken] — which [read] what
  /// [_BrushEditPressure.noteSample] answered — is HELD with the others
  /// until the readings come. When the stroke stops waiting, what waited is
  /// painted first, and the caller paints this one ([paint]).
  bool holds(
    void Function() paint, {
    required _Taken taken,
    required ({bool pressure, bool speed}) read,
  }) {
    final opens = _pressureUnread;
    _takeTheReadings(read, penPosition: taken.position);
    if (opens && !_pressureUnread) {
      _OpeningMarks.read(taken.at);
    }
    final sample = _waitingSample(paint, taken, opens: opens);
    final lands = _landing?.holds(sample) ?? false;
    final held =
        _waiting ??
        (lands ? _waiting = _Wait(since: _press!.at) : null);
    if (held == null) {
      return false;
    }
    // In the list first: the sample that brought the reading is owed a
    // correction like the ones it fills.
    held.samples.add(sample);
    if (lands ||
        (_awaitsAReading || _awaitsACorrection) &&
            taken.at - held.since <= _patience) {
      _paintWhatIsKnown(heardAt: taken.at);
      return true;
    }
    held.samples.removeLast();
    _OpeningMarks.all(taken.at);
    _paintWaiting();
    return false;
  }

  /// What the sample at [penPosition] [read] stands in for in what waited,
  /// and is read from here on.
  void _takeTheReadings(
    ({bool pressure, bool speed}) read, {
    required CanvasPoint penPosition,
  }) {
    if (_waiting != null) {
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
      // off — the direction its opening segment is drawn along. A landing
      // says its own once it is laid ([_paintWaiting]).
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
  }

  /// The contact ended: what still waited for its first readings lands with
  /// what the device reported — a tap too short for the device to measure
  /// still leaves its dot — and its landing says how it was laid.
  void stopWaiting() {
    if (_waiting != null) {
      _paintWaiting();
    }
    final said = _landing?.said;
    if (said != null) {
      _state._pressure.noteArc(said);
    }
  }

  /// Drops whatever waits, unpainted — the stroke's teardown.
  void clear() {
    _waiting = null;
    _press = null;
    _landing = null;
  }

  /// Paints, while the opening waits, the samples whose force is known by
  /// now: up to the last of them the platform has recorded one for, each as
  /// it is painted when the wait ends ([_takeRecordedPressures]).
  ///
  /// ⛔Not one more: past that sample a force may still come for each, and
  /// what is shown once is seen. Nor any while something else is waited for
  /// that a force says nothing of — a speed, a direction, a landing's arc.
  void _paintWhatIsKnown({required Duration heardAt}) {
    if (_landing != null || _awaitsTheMove) {
      return;
    }
    final waiting = _waiting!;
    final known =
        1 +
        waiting.samples.lastIndexWhere(
          (sample) =>
              sample.opens &&
              _state._pressure.recordedPressure(sample.at) != null,
        );
    if (known == 0) {
      return;
    }
    final ready = waiting.letGo(known, heardAt: heardAt);
    _OpeningMarks.first(heardAt);
    waiting.own += _takeRecordedPressures(ready);
    ready.forEach(_paintWaited);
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
      (_pressureUnread && _reads(BrushInputSource.pressure)) || _awaitsTheMove;

  /// Whether what it has not read is what a move says: its speed, or which
  /// way it set off.
  bool get _awaitsTheMove =>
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
  /// landing then waits ([_Landing]) with no sample of the opening among
  /// those held. ↩️This asked for the last of them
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
  /// A landing is laid with them ([_Landing.laid]): its own samples let go,
  /// and the arc's points before the first past it.
  void _paintWaiting() {
    final waiting = _waiting!;
    _waiting = null;
    final held = waiting.samples;
    final samples = held.isEmpty
        ? held
        : waiting.letGo(held.length, heardAt: held.last.at);
    waiting.own += _takeRecordedPressures(samples);
    _state._pressure.noteOpened(waiting);
    final landing = _landing?.laid;
    if (landing != null) {
      // The line sets off the way the landing is laid, not the way its own
      // samples went, so the press is drawn that way.
      _pressDirection =
          strokeDirectionDegrees(
            from: landing.press.position,
            to: landing.arc?[1] ?? landing.past.position,
          ) ??
          _pressDirection;
    }
    for (final sample in samples) {
      if (landing != null && landing.within.contains(sample)) {
        continue;
      }
      if (identical(sample, landing?.past)) {
        _layTheLanding(landing!);
      }
      _paintWaited(sample);
    }
  }

  /// Paints one [sample] that waited, with what it reads and the lean the
  /// platform has since measured for it.
  void _paintWaited(_WaitingSample sample) {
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

  /// Lays the points of [landing]'s arc short of the sample past it, as
  /// samples taken between the press and that one: each at its share of the
  /// way in time and in what the pen read, the curve's parameter for the
  /// share — as the post-correction reads its curve's ([laidBezier]).
  void _layTheLanding(_LaidLanding landing) {
    final (:press, within: _, :past, :arc) = landing;
    if (arc == null) {
      return;
    }
    final laid = laidBezier(arc);
    final steps = laid.length;
    final span = past.at - press.at;
    for (var step = 1; step < steps; step += 1) {
      final share = step / steps;
      _state._stroke.paintReading(
        readingsBetween(press.readings, past.readings, share),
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

  /// The sample just noted, as it was [taken] and as it waits.
  _WaitingSample _waitingSample(
    void Function() paint,
    _Taken taken, {
    required bool opens,
  }) => _WaitingSample(
    taken: taken,
    opens: opens,
    readings: _state._readings,
    paint: paint,
  );
}

/// When and where a sample was taken: its position, on the canvas, and where
/// it was seen in the view — whose axes are the screen's however the canvas is
/// turned, and a phone tells a finger along those ([_Landing]).
typedef _Taken = ({Duration at, CanvasPoint position, Offset seen});

/// One wait of a stroke's ([_BrushEditOpening._waiting]): the samples it
/// holds still, and what is said of it as it ends ([_BrushEditPressure
/// .noteOpened]).
class _Wait {
  _Wait({required this.since});

  /// The press's time, which the patience is counted from.
  final Duration since;
  final List<_WaitingSample> samples = [];

  /// How long after the press the sample was taken that let the first of
  /// them go, and the last.
  Duration? first;
  Duration last = Duration.zero;

  /// How many it held in all, and how many of them had a force of their own.
  int held = 0;
  int own = 0;

  /// The first [count] of them, held no more — on hearing the sample taken
  /// [heardAt].
  List<_WaitingSample> letGo(int count, {required Duration heardAt}) {
    final gone = samples.sublist(0, count);
    samples.removeRange(0, count);
    held += count;
    last = heardAt - since;
    first ??= last;
    return gone;
  }
}

/// One sample a stroke holds while it waits for its first readings
/// ([_BrushEditOpening._waiting]): its own lean and twist and what it paints,
/// and the pressure and speed it will be painted with — its own, the first
/// reading that came after it ([_BrushEditOpening._fillWaiting]), or, when
/// none came, what the device reported in the reading's place.
class _WaitingSample {
  _WaitingSample({
    required this.taken,
    required this.opens,
    required this.readings,
    required this.paint,
  });

  final _Taken taken;

  /// When the sample was taken — the key its platform record is under.
  Duration get at => taken.at;

  /// Where the pen was, before any smoothing: the press's is where the
  /// stroke's direction is measured from.
  CanvasPoint get position => taken.position;

  /// Where that is in the view ([_Taken]).
  Offset get seen => taken.seen;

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
