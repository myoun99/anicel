import 'package:anicel/src/ui/audio/audio_conform_store.dart';
import 'package:anicel/src/ui/media/viewer_sound.dart';
import 'package:anicel/src/ui/playback/audio_windowed_upload.dart';

/// A [ViewerSound] that records what a run asked of it, and whose device
/// clock the test moves by hand — for every surface that runs one: the
/// media viewer and the import window's preview ask the same things of the
/// same sound ([MediaRun]).
///
/// ⚠️The clock stands still until a test moves it ([at], [playOn]): a
/// position that ran on its own would decide when a run of pictures ends —
/// and since a movie's pictures follow its sound (`MediaRun`), so it does.
/// It starts where a play or a resume asks, as a device does.
class RecordingViewerSound extends ViewerSound {
  RecordingViewerSound(AudioConformStore store) : super(conformStore: store);

  /// Each file a press played, the second it asked to start from, and how
  /// loud.
  final List<String> played = [];
  final List<double> from = [];
  final List<double> gains = [];

  int holds = 0;
  int resumes = 0;
  int stops = 0;
  int keeps = 0;

  /// Where the device has got to while it carries a sound.
  double at = 0;

  /// Whether the device has reached the end of the file it was given.
  bool hasEnded = false;

  /// How long the file is, when a test says: [playOn] stops there and the
  /// device has ended, as one does at the end of what it was handed.
  double? length;

  /// Whether its output went away, till it is made ready again.
  bool outputGone = false;

  @override
  bool get lostItsOutput => outputGone;

  bool _carrying = false;
  bool _held = false;

  /// The device plays on by [time] — while it carries a sound and is not
  /// held.
  void playOn(Duration time) {
    if (!_carrying || _held) {
      return;
    }
    at += time.inMicroseconds / Duration.microsecondsPerSecond;
    final end = length;
    if (end != null && at >= end) {
      at = end;
      hasEnded = true;
    }
  }

  /// On the device.
  static const OutputArm armed = OutputArmed(deviceRate: 48000, cannotPlay: {});

  /// What a press, or a run asking again for its sound ([prepare]), is
  /// answered: [armed], unless a test says the sound is on its way
  /// ([OutputComing]) or will never come ([OutputRefused]).
  OutputArm answers = armed;

  /// Each time a run that waits for its sound asked for it again.
  int prepares = 0;

  @override
  bool get isCarrying => _carrying;

  @override
  OutputArm play(String sourcePath, {double fromSeconds = 0, double gain = 1}) {
    played.add(sourcePath);
    from.add(fromSeconds);
    gains.add(gain);
    if (answers is! OutputArmed) {
      _carrying = false;
      return answers;
    }
    _carrying = true;
    _held = false;
    at = fromSeconds;
    hasEnded = false;
    return answers;
  }

  /// Armed where [fromSeconds] says, and not started: a [resume] starts it.
  @override
  OutputArm prepare(
    String sourcePath, {
    required double fromSeconds,
    required double gain,
  }) {
    prepares += 1;
    if (answers is! OutputArmed) {
      _carrying = false;
      return answers;
    }
    outputGone = false;
    _carrying = true;
    _held = true;
    at = fromSeconds;
    hasEnded = false;
    return answers;
  }

  @override
  void hold() {
    holds += 1;
    _held = true;
  }

  /// Each second a held sound was picked back up from.
  final List<double> resumedFrom = [];

  /// Each second a resume found its sound on its way at ([answers]): nothing
  /// started there, and the device stands silent where it was, as the
  /// viewer's does while its window is read ([ViewerSound.resume]).
  final List<double> foundComingAt = [];

  @override
  bool resume(double fromSeconds) {
    if (answers is! OutputArmed) {
      foundComingAt.add(fromSeconds);
      _held = true;
      return false;
    }
    resumes += 1;
    resumedFrom.add(fromSeconds);
    _held = false;
    at = fromSeconds;
    return true;
  }

  /// The frame time each look that kept the sound streaming was told.
  final List<Duration?> keptAt = [];

  @override
  void keepStreaming({required Duration? frameTime}) {
    keeps += 1;
    keptAt.add(frameTime);
  }

  @override
  void stop() {
    stops += 1;
    _carrying = false;
  }

  /// The frame time each reading of the clock was asked for.
  final List<Duration?> askedAt = [];

  /// How far what is heard trails where the device has got to — the
  /// latency a real device holds back. None unless a test says.
  double lag = 0;

  @override
  ({double seconds, bool ended})? heardAt({Duration? frameTime}) {
    askedAt.add(frameTime);
    return _carrying ? (seconds: at - lag, ended: hasEnded) : null;
  }
}
