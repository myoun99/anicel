import 'dart:developer' show Timeline;
import 'dart:math' as math;

import 'device_clock_line.dart';
import 'frame_time_on_device.dart';

/// Where a LISTENER is on a device's run — the sample being heard — at the
/// moment a frame is shown: the line through the device's stair
/// ([DeviceClockLine]) where it stands now, carried on at the device's
/// rate to that moment on the device's clock ([FrameTimeOnDevice]), less
/// what the device still holds to play — its latency — and less the user's
/// own correction, folded into the lap last
/// ([DeviceClockLine.foldedIntoTheLap]).
///
/// 🚨ONE READING for everything that puts a picture beside a device's
/// sound — the canvas's transport and the media viewer's sound
/// (viewer-plays-by-the-one-playback-law ④-b). ↩️The viewer read the
/// samples HANDED to the device, the stair, as its tick ran: its picture
/// ran ahead of what was heard by the device's latency, and the user's
/// correction never reached it.
///
/// 🚨THE LINE IS READ NOW AND CARRIED ON TO THE MOMENT. A frame is shown a
/// little after its tick runs (`frameShownAt` — two or three refreshes, on
/// Windows), and the device will have been handed more by then: read AT
/// that moment, the line would be held back by what the device holds now
/// ("never ahead of the sound" — its guard against a device whose
/// callbacks have stopped). Read now, every guard of the line keeps its
/// meaning, and what the device plays in between is its rate.
///
/// 🚨NEVER A STEP BACK — only the fold into the lap goes back (F-364, 유저
/// 2026-10-15: 「재생중에, 아직 초록바가 안된 곳으로, 초록바가 차기
/// 시작하는곳으로 재생헤드가 점프해버려서 거기서 재생되는 버그」). A
/// playhead takes a reading that steps back for the lap wrapping
/// (`playheadWay`): it walks on round the end, and where the clock waits for
/// a picture it stands before the first frame not made yet — on the green
/// bar's last. Every stage of this reading can step back: the line where its
/// highest point grows old ([DeviceClockLine]), and the moment it is
/// carried on to, which is estimated afresh at every look — when a run's
/// scenes turn short after long ones the vblank claims start again on an
/// earlier vblank (`PresentClaims`; 🔬one look in 120,716 on the glass went
/// back a whole film frame, 41.7ms). So what is kept is the furthest sample
/// heard under the arm, counted on through every lap, and the fold is the
/// last thing done to it. ↩️The line kept the furthest count it read, and
/// everything done to that count after was free to go back.
final class HeardOnTheDevice {
  /// [frameClockNow] reads the frame clock — the clock the engine's frame
  /// times are on (Dart's timeline clock, which the engine takes them
  /// from); a test hands its own.
  HeardOnTheDevice({int Function()? frameClockNow})
    : _frameClockNow = frameClockNow ?? _timelineNow;

  static int _timelineNow() => Timeline.now;

  final int Function() _frameClockNow;
  final DeviceClockLine _line = DeviceClockLine();
  final FrameTimeOnDevice _frameTime = FrameTimeOnDevice();
  int _deviceRate = 0;

  /// The furthest sample heard under this arm, counted on through every
  /// lap — null until the arm's first reading.
  int? _furthest;

  /// How long a device that plays may count nothing on before it is taken
  /// for one that will not ([standsStill]): far past any callback, and past
  /// the time a lost device takes to be opened again on another
  /// (🔬63–272 ms an open), and a headset that is slow to begin — which is
  /// waited for and heard. ⚠️Two seconds is mine (타임라인/콘티 2026-12-30),
  /// not the user's and not measured on a slow one: longer, and a play on a
  /// dead device looks as if it had not begun; shorter, and one that was
  /// only slow plays with no sound.
  static const Duration standsStillAfter = Duration(seconds: 2);

  /// The most one look counts towards that: looks come at every vsync, and
  /// an app that stood — put behind another, with its device — saw nothing
  /// stand in the meantime.
  static const Duration _aLookCounts = Duration(milliseconds: 250);

  /// The count at the latest look and when that was, and how long the looks
  /// have seen it stand.
  int? _countedTo;
  int _lookedAtMicros = 0;
  int _stoodMicros = 0;

  /// The device was started afresh ([DeviceClockLine.arm]): what was heard
  /// before is of another run.
  void arm({
    required int deviceRate,
    required int carriesFor,
    int lapFrom = 0,
    int lapSamples = 0,
  }) {
    _deviceRate = deviceRate;
    _furthest = null;
    _countedTo = null;
    _line.arm(
      deviceRate: deviceRate,
      carriesFor: carriesFor,
      lapFrom: lapFrom,
      lapSamples: lapSamples,
    );
  }

  /// Whether the device, playing, has handed nothing for
  /// [standsStillAfter] of its own clock, over every look since: whatever
  /// ails it, a picture that goes by it stands with it — so whoever reads
  /// it goes on without (유저 2026-12-30: 「끄고 재생하니까 재생이
  /// 시작안되거든?」). ⛔Ask it of a device that is playing alone: one that
  /// is silent counts nothing either.
  bool standsStill(DeviceClockReading clock) {
    if (_countedTo == clock.stairSamples) {
      _stoodMicros += math.min(
        clock.nowMicros - _lookedAtMicros,
        _aLookCounts.inMicroseconds,
      );
    } else {
      _countedTo = clock.stairSamples;
      _stoodMicros = 0;
    }
    _lookedAtMicros = clock.nowMicros;
    return _stoodMicros >= standsStillAfter.inMicroseconds;
  }

  /// The sample heard at [frameTime] — the moment the frame the reading is
  /// for is shown, on the frame clock — or at [clock]'s own time without
  /// one. Short of the arm's first sample while the device's latency
  /// drains.
  int heard(
    DeviceClockReading clock, {
    Duration? frameTime,
    required int latencySamples,
    required int userOffsetSamples,
  }) {
    final count =
        _line.read(clock) + _playedUntilShown(clock.nowMicros, frameTime);
    // Taken off BEFORE the count is folded into the loop: the lap that is
    // heard is not the lap that is handed.
    final heard = _heardOf(count, latencySamples, userOffsetSamples);
    final furthest = _furthest = math.max(_furthest ?? heard, heard);
    return _line.foldedIntoTheLap(furthest);
  }

  /// The silence a run started at [deviceNowMicros] is to hand AHEAD of its
  /// first sample, for that sample to be heard as the frame at [frameTime]
  /// is shown: the samples the device plays until then, less what it holds
  /// and the user's correction — what [heard] reads past the count at that
  /// look. None where they come to more: the sample is heard after the
  /// frame is shown then, and the frame stands until it is.
  ///
  /// 🚨THE RUN'S FIRST SAMPLE IS HEARD WITH ITS FIRST PICTURE (board
  /// a-start-is-heard-ahead-of-its-first-picture — 유저 2026-10-08: 「소리
  /// 싱크나 영상이 정확한 것이 제일 최우선」). A frame is shown refreshes
  /// after the look that starts its run (two or three on Windows —
  /// `frameShownAt`), often longer than the device takes to play what it is
  /// handed. A run started ON its first sample was heard that much ahead of
  /// its first picture: the first look read a frame or two on, and the
  /// frames between were never shown — at every start, seek, wait's end and
  /// clock put back. ⛔Not started on the sound from before the first
  /// sample: that would be heard over the first picture.
  int leadFor({
    required int deviceNowMicros,
    required Duration? frameTime,
    required int latencySamples,
    required int userOffsetSamples,
  }) => math.max(
    0,
    _heardOf(
      _playedUntilShown(deviceNowMicros, frameTime),
      latencySamples,
      userOffsetSamples,
    ),
  );

  /// What the device plays from [deviceNowMicros] until the frame at
  /// [frameTime] is shown — nothing without one.
  int _playedUntilShown(int deviceNowMicros, Duration? frameTime) {
    if (frameTime == null) {
      return 0;
    }
    final onTheDevice = _frameTime.onDevice(
      deviceNowMicros: deviceNowMicros,
      frameNowMicros: _frameClockNow(),
      frameMicros: frameTime.inMicroseconds,
    );
    return (onTheDevice - deviceNowMicros) *
        _deviceRate ~/
        Duration.microsecondsPerSecond;
  }

  /// The sample heard at [clock]'s own time, counted on through every lap —
  /// the reading of one who LISTENS rather than one who shows: a take placed
  /// by the moment its anchor was heard (`AudioRecorder.capturedAt`). Not
  /// held to the furthest a picture's reading got (those are read at the
  /// moments frames are shown, ahead of now) and not folded into the lap.
  int heardNow(
    DeviceClockReading clock, {
    required int latencySamples,
    required int userOffsetSamples,
  }) => _heardOf(_line.read(clock), latencySamples, userOffsetSamples);

  /// What is HEARD of a [count] handed: it trails the count by the device's
  /// latency, and by the user's own correction on top of it — sound that
  /// reaches the ear later still, where no device says so.
  ///
  /// 🚨THE CORRECTION IS TAKEN OFF, AS THE LATENCY IS (board
  /// av-offset-sign-is-backwards, 10-16). The settings say a positive one
  /// shows the picture LATER, for sound that arrives late — a wireless hop,
  /// a receiver — and sound that arrives late is an earlier sample heard.
  /// ↩️It was added, from the first clock on (`audioClockFrame`, 07-21): a
  /// positive setting showed the picture EARLIER, and wireless headphones
  /// set as the settings say were twice as far out.
  static int _heardOf(int count, int latencySamples, int userOffsetSamples) =>
      count - latencySamples - userOffsetSamples;
}
