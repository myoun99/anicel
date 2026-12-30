import 'dart:developer' show Timeline;
import 'dart:ffi';
import 'dart:io' show Platform;

/// Now, on the clock the OS stamps a pointer's events by, in microseconds.
///
/// On Apple's that is the time the machine has been awake: a UITouch and an
/// NSEvent say the seconds since it started, its sleep left out. ⛔Not the
/// frames' clock there ([Timeline.now]), which need not stop while the
/// machine sleeps: read against it, a touch on an iPad that slept an hour
/// waited an hour.
///
/// On a Mac that had slept, the two were seen to stand apart by what it slept
/// (검증/맥 2026-12-29, macOS 27.2). ⚠️So a test stamps its pointers by this
/// too: by the frames' clock it is red on every Mac that has slept.
/// UNVERIFIED-ON-DEVICE: that a touch's own stamp leaves the sleep out.
int pointerStampMicros() => Platform.isIOS || Platform.isMacOS
    ? _clockGettimeNsecNp(_clockUptimeRaw) ~/ 1000
    : Timeline.now;

/// `CLOCK_UPTIME_RAW`, as `<time.h>` numbers it.
const int _clockUptimeRaw = 8;

final int Function(int clock) _clockGettimeNsecNp = DynamicLibrary.process()
    .lookupFunction<Uint64 Function(Uint32), int Function(int)>(
      'clock_gettime_nsec_np',
      isLeaf: true,
    );
