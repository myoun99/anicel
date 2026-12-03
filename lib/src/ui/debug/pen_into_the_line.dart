import '../../models/canvas_point.dart';
import 'measurement_mode.dart';

/// What the newest stroke's pen samples were as they went into its line
/// ([PenIntoTheLine]), times in microseconds, samples counted from 1: how
/// many; when the first came after the press; the longest wait between two
/// and the quickest step between two (canvas px a millisecond), each with
/// the sample it came to; how many came from before the pen time the frames
/// had taken the line to, and the most behind of them; and how many came
/// no later than the sample before.
typedef PenIntoTheLineSaid = ({
  int points,
  int firstMicros,
  int gapMicros,
  int gapNth,
  double fastPxPerMs,
  int fastNth,
  int late,
  int lateMostMicros,
  int back,
});

/// 🔬THE TIMES A STROKE'S PEN SAMPLES GO INTO ITS LINE AT
/// (`_BrushEditStroke.paintSampleAt`), told for the newest stroke. The
/// frame statistics read it (`FrameStats`, the debug window), and nothing
/// is told while the window is shut.
///
/// 🐞검증/서피스 · 🤖AI 검증 2026-12-03 (card
/// every-path-takes-every-point-the-os-saw): the old kit's mouse still
/// looped at its first bend with the press kept from when it was made
/// (b03df89bd). A line closes on the pen as the pen's time goes on
/// (`StrokeStabilizer`), and samples bunched in time past a turn run it on
/// the way it went — whether the device's line is handed such a bunch,
/// nothing could say. A bunch shows as a quick step, a time gone missing
/// as a long wait, and the frames taking the line on past samples still
/// on their way as late ones.
abstract final class PenIntoTheLine {
  /// The newest stroke's samples so far — null till one went in since its
  /// press, or while none was pressed with the window up.
  static PenIntoTheLineSaid? get newest => _newest;
  static PenIntoTheLineSaid? _newest;

  /// The newest stroke's press, and its latest sample — null till then.
  static Duration? _pressAt;
  static ({Duration at, CanvasPoint pen})? _last;

  /// A stroke was pressed at [at], the pen's time: its samples are told
  /// from here.
  static void pressed(Duration at) {
    if (!MeasurementMode.debugWindow.value) {
      return;
    }
    _pressAt = at;
    _last = null;
    _newest = null;
  }

  /// The pen at [pen], taken at [at], went into the line — which stood at
  /// [lineAt] on the pen's clock, where a line steadies it.
  static void took(CanvasPoint pen, {required Duration at, Duration? lineAt}) {
    final pressAt = _pressAt;
    if (!MeasurementMode.debugWindow.value || pressAt == null) {
      return;
    }
    final before = _newest;
    final last = _last;
    _last = (at: at, pen: pen);
    final nth = (before?.points ?? 0) + 1;
    final behind = lineAt == null ? 0 : (lineAt - at).inMicroseconds;
    final late = behind > 0;
    if (before == null || last == null) {
      _newest = (
        points: nth,
        firstMicros: (at - pressAt).inMicroseconds,
        gapMicros: 0,
        gapNth: 0,
        fastPxPerMs: 0,
        fastNth: 0,
        late: late ? 1 : 0,
        lateMostMicros: late ? behind : 0,
        back: 0,
      );
      return;
    }
    final step = (at - last.at).inMicroseconds;
    final pace = step > 0 ? pen.distanceTo(last.pen) * 1000 / step : 0.0;
    final longer = step > before.gapMicros;
    final quicker = pace > before.fastPxPerMs;
    _newest = (
      points: nth,
      firstMicros: before.firstMicros,
      gapMicros: longer ? step : before.gapMicros,
      gapNth: longer ? nth : before.gapNth,
      fastPxPerMs: quicker ? pace : before.fastPxPerMs,
      fastNth: quicker ? nth : before.fastNth,
      late: before.late + (late ? 1 : 0),
      lateMostMicros: late && behind > before.lateMostMicros
          ? behind
          : before.lateMostMicros,
      back: before.back + (step <= 0 ? 1 : 0),
    );
  }

  /// Nothing told yet: what was told while the statistics were last up
  /// says nothing of now.
  static void forget() {
    _pressAt = null;
    _last = null;
    _newest = null;
  }
}
