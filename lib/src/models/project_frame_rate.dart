/// A project's frame rate as an EXACT rational. 23.976 is not a number —
/// it is 24000/1001, and every professional tool stores it that way. A
/// double drifts: 3600s of playback at `1/23.976` accumulates error that
/// no amount of careful rounding downstream can undo.
///
/// [countingBase] is the separate, integer question of "how many frames
/// do we COUNT to a second" — 24 for both 24 and 23.976, exactly as a
/// broadcast timecode counts 24 frames per second in a 23.976 timeline.
/// Every integer-frame surface (the sheet rows, the grid, the 6f lines,
/// the second labels) keeps using it and never sees the fraction. That is
/// why this migration is small: only the four places that convert frames
/// to REAL TIME care about the numerator and denominator.
class ProjectFrameRate {
  const ProjectFrameRate({
    required this.numerator,
    required this.denominator,
    required this.countingBase,
  });

  /// A whole-number rate, where counting and timing agree.
  const ProjectFrameRate.integer(int fps)
    : numerator = fps,
      denominator = 1,
      countingBase = fps;

  /// An NTSC pulldown rate: [base] slowed by exactly 1000/1001.
  const ProjectFrameRate.ntsc(int base)
    : numerator = base * 1000,
      denominator = 1001,
      countingBase = base;

  /// Frames per [denominator] seconds. 24000/1001 = 23.976…
  final int numerator;
  final int denominator;

  /// The integer frames-per-second the sheet and the grid count with.
  final int countingBase;

  static const ProjectFrameRate fps24 = ProjectFrameRate.integer(24);

  /// The rate a project is best based on: 23.976 — a new project starts on
  /// it, and the picker marks it. 🗣️new-project-default-fps-23976 (유저
  /// 2026-10-06): 「프로젝트 기본 fps 23.976으로하자」 · 🗣️F-567 (유저
  /// 2026-11-05): 「23.976 오른쪽에 추천 … 24가 아니라 23.976을 베이스로 해야
  /// 영상 임포트할때도 소리 안어긋나서」. A getter, not a constant: as a
  /// constant every `ntsc(24)` that means 23.976 itself would be pressed to
  /// read as the recommendation (`use_named_constants`).
  static ProjectFrameRate get recommended => const ProjectFrameRate.ntsc(24);

  /// The picker's menu, in the order it shows them.
  static const List<ProjectFrameRate> presets = [
    ProjectFrameRate.integer(8),
    ProjectFrameRate.integer(12),
    ProjectFrameRate.integer(15),
    ProjectFrameRate.ntsc(24), // 23.976
    ProjectFrameRate.integer(24),
    ProjectFrameRate.integer(25),
    ProjectFrameRate.ntsc(30), // 29.97
    ProjectFrameRate.integer(30),
    ProjectFrameRate.integer(48),
    ProjectFrameRate.integer(50),
    ProjectFrameRate.ntsc(60), // 59.94
    ProjectFrameRate.integer(60),
  ];

  bool get isInteger => denominator == 1;

  /// For display and for the rare consumer that genuinely wants a double
  /// (a pixels-per-second layout, say). Never use this for timing.
  double get approximateFps => numerator / denominator;

  /// `24 fps`, `23.976 fps` — trailing zeros trimmed.
  String get label => framesPerSecondLabel(approximateFps);

  /// `24`, `23.976` — [label]'s number alone.
  String get figure => framesPerSecondFigure(approximateFps);

  /// What ffmpeg wants for `-framerate` / `-r`: it takes the fraction
  /// directly, so an NTSC export is exact rather than 23.976-rounded.
  String get ffmpegRateArgument =>
      isInteger ? '$numerator' : '$numerator/$denominator';

  // --- Exact conversions. Integers only: a 64-bit int holds a 3-hour
  // timeline in samples with 5 orders of magnitude to spare, and unlike a
  // double it cannot lose the low bits as the timeline grows. ---

  /// The frame showing at [elapsed] of wall clock. Truncating (not
  /// rounding) is what makes playback DROP frames under load instead of
  /// slowing down — the frame you are late for is already gone.
  int frameAtElapsed(Duration elapsed) {
    final micros = elapsed.inMicroseconds;
    if (micros <= 0) {
      return 0;
    }
    return micros * numerator ~/ (denominator * Duration.microsecondsPerSecond);
  }

  /// When [frame] begins, exactly.
  Duration frameStart(int frame) =>
      Duration(microseconds: frameStartMicroseconds(frame));

  int frameStartMicroseconds(int frame) =>
      frame * denominator * Duration.microsecondsPerSecond ~/ numerator;

  /// When [frame] begins, in seconds — for the consumers that must hand a
  /// decimal to something outside our control (ffmpeg's `adelay`/`atrim`).
  /// The frame count is reduced exactly first, so the only rounding is the
  /// final divide.
  double frameStartSeconds(int frame) =>
      frameStartMicroseconds(frame) / Duration.microsecondsPerSecond;

  /// The first device sample belonging to [frame] — the mixer's whole
  /// reason for existing. Sample-exact at any distance from zero, so clip
  /// starts land within ±1 sample no matter how long the movie runs.
  ///
  /// Rounds UP deliberately. At 29.97 frame 1 begins at sample 1601.6, and
  /// sample 1601 is still inside frame 0 — truncating would start a clip a
  /// sample BEFORE the frame that owns it, and [sampleToFrame] would then
  /// report the previous frame for the position we just scheduled. Rounding
  /// up is the only choice that makes the pair round trip.
  int frameToSample(int frame, int sampleRate) {
    if (frame <= 0) {
      return 0;
    }
    return _ceilDiv(frame * sampleRate * denominator, numerator);
  }

  /// This rate as a SOURCE's own clock counts it, when the project plays
  /// its sounds at [speed] — the conform's pull (EXPORT-AUDIO ④), which
  /// plays 1.001 seconds of a 23.976 take in each second of a 24 project to
  /// keep it in step. A project frame lasts [speed] times as long in the
  /// source, so this is `rate / speed`, reduced: the source sample where
  /// project frame n begins is its [frameToSample] — rounded up, for the
  /// reason the mixer's is — and a movie written at it maps frame n to
  /// frame n.
  ProjectFrameRate inSourceTime(({int numerator, int denominator}) speed) {
    final frames = numerator * speed.denominator;
    final seconds = denominator * speed.numerator;
    final common = frames.gcd(seconds);
    return ProjectFrameRate(
      numerator: frames ~/ common,
      denominator: seconds ~/ common,
      countingBase: countingBase,
    );
  }

  /// The frame containing device sample [sample]. The inverse the audio
  /// clock reads back once the device, not a timer, drives playback.
  int sampleToFrame(int sample, int sampleRate) =>
      sample * numerator ~/ (sampleRate * denominator);

  /// Whole frames covering an EXACT duration of [seconds]/[per] seconds,
  /// rounded up. Callers with a rational source (a bucket count over a
  /// bucket rate) should use this and never touch a double: at 24fps a
  /// 2-second file computed as `2.0 * 24` yields 48.000000000000004, and
  /// a naive `.ceil()` invents a 49th frame of silence.
  int framesCoveringExactSeconds(int seconds, int per) {
    final denominatorProduct = per * denominator;
    if (denominatorProduct <= 0) {
      return 0;
    }
    return _ceilDiv(seconds * numerator, denominatorProduct);
  }

  /// Whole frames covering [seconds], rounded up — for the one source
  /// that is genuinely a double (ffprobe's reported file duration). A
  /// value within a millionth of a frame of a whole one IS whole; float
  /// noise must not buy a frame the file does not have.
  int framesCoveringSeconds(double seconds) {
    if (!seconds.isFinite || seconds <= 0) {
      return 0;
    }
    final exact = seconds * numerator / denominator;
    final nearest = exact.roundToDouble();
    if ((exact - nearest).abs() < 1e-6) {
      return nearest.toInt();
    }
    return exact.ceil();
  }

  ProjectFrameRate copyWith({
    int? numerator,
    int? denominator,
    int? countingBase,
  }) {
    return ProjectFrameRate(
      numerator: numerator ?? this.numerator,
      denominator: denominator ?? this.denominator,
      countingBase: countingBase ?? this.countingBase,
    );
  }

  Map<String, dynamic> toJson() => {
    'numerator': numerator,
    'denominator': denominator,
    'countingBase': countingBase,
  };

  factory ProjectFrameRate.fromJson(Map<String, dynamic> json) =>
      ProjectFrameRate(
        numerator: json['numerator'] as int,
        denominator: json['denominator'] as int,
        countingBase: json['countingBase'] as int,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProjectFrameRate &&
          other.numerator == numerator &&
          other.denominator == denominator &&
          other.countingBase == countingBase;

  @override
  int get hashCode => Object.hash(numerator, denominator, countingBase);

  @override
  String toString() =>
      'ProjectFrameRate($numerator/$denominator, base: $countingBase)';
}

/// Integer division rounding up, for non-negative operands.
int _ceilDiv(int a, int b) => (a + b - 1) ~/ b;

/// THE seconds+frames notation (秒+コマ): `2+3`, `2+12`, `0+0`.
///
/// One function for every surface that prints a duration this way — the
/// timeline's block labels and counter, the storyboard's cut blocks, and
/// the conte sheet's TIME column. They used to be two that differed only
/// in zero padding, which meant the same 51 frames read `2+03` on screen
/// and `2+3` on paper (user: "타임라인도 0패딩 없애자. 통일하게").
///
/// [framesPerSecond] is the COUNTING base, never the exact fraction: this
/// is the integer-frame surface ProjectFrameRate.countingBase exists for.
String secondsPlusFramesLabel(int frames, int framesPerSecond) {
  final (:seconds, frames: left) = durationSecondsAndFrames(
    frames,
    framesPerSecond,
  );
  return '$seconds+$left';
}

/// A count of [frames] as a timecode, `00:00:02:03` — hours, minutes,
/// seconds and frames, counted at the base as every surface counts
/// ([ProjectFrameRate]): a 23.976 timeline counts 24 to a second. A second's
/// frames read from [framesFrom], as a place on the ruler reads its first.
String timecodeLabel(
  int frames,
  int framesPerSecond, {
  int framesFrom = 0,
}) {
  final (:seconds, frames: left) = durationSecondsAndFrames(
    frames,
    framesPerSecond,
  );
  return [
    seconds ~/ 3600,
    seconds ~/ 60 % 60,
    seconds % 60,
    framesFrom + left,
  ].map((part) => '$part'.padLeft(2, '0')).join(':');
}

/// `24 fps`, `23.976 fps` — a rate as every surface says it, trailing zeros
/// trimmed: a project's ([ProjectFrameRate.label]) and a movie's own, which
/// the decoder hands over as a number (the media pool's 비디오 정보,
/// asset-placement-presets Q4).
String framesPerSecondLabel(double fps) => '${framesPerSecondFigure(fps)} fps';

/// [framesPerSecondLabel]'s number alone: `24`, `23.976`.
String framesPerSecondFigure(double fps) => fps
    .toStringAsFixed(3)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '');

/// A running time the way a conte's cover prints it — minutes, seconds and
/// frames: `20:52+12`.
String runningTimeLabel(int frames, int framesPerSecond) {
  final (:seconds, frames: left) = durationSecondsAndFrames(
    frames,
    framesPerSecond,
  );
  final clock = '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  return '$clock+$left';
}

/// A duration of [frames] split the one way every surface prints it: the
/// whole seconds, and the frames left over (秒+コマ) — for the notations
/// above and for a sheet that prints the two in boxes of their own (the
/// cut envelope's).
///
/// ⛔ONE split. The notations each divided by the rate themselves, and the
/// envelope a third time; three copies of one division are three answers
/// the day one of them guards a zero rate and the others do not.
({int seconds, int frames}) durationSecondsAndFrames(
  int frames,
  int framesPerSecond,
) {
  final fps = framesPerSecond < 1 ? 1 : framesPerSecond;
  return (seconds: frames ~/ fps, frames: frames % fps);
}

/// The frames a [seconds]+[frames] duration counts — [durationSecondsAndFrames]
/// the other way, for a field that TAKES the notation (I-24), guarding the
/// rate the way the split does.
int framesOfSecondsAndFrames(int seconds, int frames, int framesPerSecond) {
  final fps = framesPerSecond < 1 ? 1 : framesPerSecond;
  return seconds * fps + frames;
}

/// One number a count of frames is given in ([countNumbersOf]): the
/// [value] it shows — null where there is no count — what its key adds
/// ([keySuffix]: none, `-seconds`, `-koma`), the frames one step of it
/// moves ([unit]), and the count a number typed into it makes ([countOf]).
typedef CountNumber = ({
  int? value,
  String keySuffix,
  int unit,
  int Function(int typed) countOf,
});

/// The numbers a [count] of frames is given in: the count itself, or with
/// [inSeconds] its seconds and its koma at [countingBase] — 🗣️I-24 (유저
/// 2026-09-14): 「초수랑 코마랑 제대로 칸 나눠서 입력하게하고 사이에 +
/// 텍스트만 넣기 … 초수+코마 변경은 특히 여러곳에서 쓰일테니 공용화」.
///
/// ⛔ONE split for every field a count is typed or dragged in — a window's
/// count field, the end line's row, the camera path's rows. ↩️The window's
/// field and the end line's row each split and joined it themselves.
///
/// The seconds typed never go below zero, so a koma left stands; a koma
/// typed counts on into the seconds, both being one count.
List<CountNumber> countNumbersOf(
  int? count, {
  required bool inSeconds,
  required int countingBase,
}) {
  if (!inSeconds) {
    return [(value: count, keySuffix: '', unit: 1, countOf: (typed) => typed)];
  }
  final split = count == null
      ? null
      : durationSecondsAndFrames(count, countingBase);
  final seconds = split?.seconds ?? 0;
  final koma = split?.frames ?? 0;
  return [
    (
      value: split?.seconds,
      keySuffix: '-seconds',
      unit: framesOfSecondsAndFrames(1, 0, countingBase),
      countOf: (typed) =>
          framesOfSecondsAndFrames(typed < 0 ? 0 : typed, koma, countingBase),
    ),
    (
      value: split?.frames,
      keySuffix: '-koma',
      unit: 1,
      countOf: (typed) =>
          framesOfSecondsAndFrames(seconds, typed, countingBase),
    ),
  ];
}

/// The audio pull that keeps every sound's exact FRAME span across a
/// [from]→[to] rate change, or null when the question does not arise
/// (EXPORT-AUDIO ④, the RT conform semantics).
///
/// Meaningful only for a pulldown pair — same counting base, different
/// fraction (23.976↔24, 29.97↔30): the real speed shifts by 0.1% and
/// pulling the audio by the exact rational keeps frame alignment with an
/// inaudible pitch change. Across DIFFERENT counting bases (24→30) a
/// "pull" would be a 25% speed change nobody wants — sounds keep real
/// time and their frame spans simply recompute, so no choice is offered.
({int numerator, int denominator})? audioPullBetween(
  ProjectFrameRate from,
  ProjectFrameRate to,
) {
  if (from.countingBase != to.countingBase) {
    return null;
  }
  // Frame durations are den/num seconds: the pull is their exact ratio.
  final numerator = from.denominator * to.numerator;
  final denominator = from.numerator * to.denominator;
  if (numerator == denominator) {
    return null;
  }
  final divisor = numerator.gcd(denominator);
  return (
    numerator: numerator ~/ divisor,
    denominator: denominator ~/ divisor,
  );
}

/// A sound played at its own speed — the pull nothing applies.
const ({int numerator, int denominator}) noPull = (
  numerator: 1,
  denominator: 1,
);

/// [first] and then [then] — two pulls one on top of the other, as one
/// exact rational: they accumulate, and cancel (23.976→24→23.976 lands back
/// at 1/1).
({int numerator, int denominator}) pullsTogether(
  ({int numerator, int denominator}) first,
  ({int numerator, int denominator}) then,
) {
  final numerator = first.numerator * then.numerator;
  final denominator = first.denominator * then.denominator;
  final divisor = numerator.gcd(denominator);
  return (
    numerator: numerator ~/ divisor,
    denominator: denominator ~/ divisor,
  );
}

/// The rate a movie running at [movie] frames per second runs at when it
/// is [project]'s PULLDOWN PARTNER — 23.976 to a 24 project and 24 to a
/// 23.976 one, 29.97↔30, 59.94↔60 — or null when it is not.
///
/// 🗣️import-movie-fps-mismatch-notice (유저 10-06: 「알리는게 좋겠어」 ·
/// 「셋다 맞고」): such a movie is named on import, and the project may take
/// its rate. A difference that is no pair (a 30 movie in a 24 project) is
/// not named — its frames never lined up with the project's to begin with.
///
/// A decoder may spell 24000/1001 as 2997/125 or 23976/1000, so the movie
/// matches the partner within a quarter of the 0.1% that parts the two:
/// never [project] itself.
ProjectFrameRate? pulldownPartnerOf(
  ProjectFrameRate project,
  ({int numerator, int denominator}) movie,
) {
  final base = project.countingBase;
  final ntsc = ProjectFrameRate.ntsc(base);
  final ProjectFrameRate partner;
  if (project.isInteger) {
    partner = ntsc;
  } else if (project == ntsc) {
    partner = ProjectFrameRate.integer(base);
  } else {
    return null;
  }
  return _movieRunsAt(partner, movie) ? partner : null;
}

/// Whether a movie running at [movie] frames per second runs at [rate] —
/// within a quarter of the 0.1% that parts a pulldown pair, as a decoder
/// may spell 24000/1001 as 2997/125 or 23976/1000.
bool _movieRunsAt(
  ProjectFrameRate rate,
  ({int numerator, int denominator}) movie,
) {
  final apart =
      (movie.numerator * rate.denominator - rate.numerator * movie.denominator)
          .abs();
  return apart * 4000 <= rate.numerator * movie.denominator;
}

/// The rate a project made FOR a movie running at [movie] frames per second
/// runs at: the NTSC rate where the movie runs at one ([_movieRunsAt]),
/// else the whole rate nearest it — or null for a movie that names no rate,
/// which leaves a new project its own.
///
/// 🗣️I-156-Q2 (유저 2026-11-04: 「그 동영상의 fps」 · 「그런건 다 fps를
/// 기준으로 정하도록 되어있지않나? 아무튼 fps기준으로 정해짐」): a file
/// brought in as a NEW PROJECT gives the project its movie's rate.
ProjectFrameRate? projectRateOfMovie(({int numerator, int denominator}) movie) {
  if (movie.numerator <= 0 || movie.denominator <= 0) {
    return null;
  }
  final base = (movie.numerator / movie.denominator).round();
  if (base < 1) {
    return null;
  }
  final ntsc = ProjectFrameRate.ntsc(base);
  return _movieRunsAt(ntsc, movie) ? ntsc : ProjectFrameRate.integer(base);
}

/// [frame] of a [from] clock as the [to] frame that begins nearest the
/// same moment — what a SOUND's IN or OUT becomes when the project changes
/// rate and its sound keeps its real time (「오디오 타이밍 유지」). A movie's
/// keeps its PICTURE instead, through its own clock (`MovieClock`).
int frameAtSameTime(
  int frame, {
  required ProjectFrameRate from,
  required ProjectFrameRate to,
}) {
  final scaled = frame * to.numerator * from.denominator;
  final per = to.denominator * from.numerator;
  return (2 * scaled + per) ~/ (2 * per);
}
