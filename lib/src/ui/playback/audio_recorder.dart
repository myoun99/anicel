import 'dart:async';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../../native/qa_audio_device.dart';
import '../../services/playback/device_clock_line.dart';

/// A finished take: what the microphone delivered, plus what it means.
class AudioRecording {
  const AudioRecording({
    required this.samples,
    required this.channels,
    required this.sampleRate,
    required this.droppedFrames,
    this.microphone = TakeMicrophone.asChosen,
  });

  /// Interleaved float32, exactly as captured — the device's own channel
  /// count (a mono mic records mono; a stereo interface records stereo).
  final Float32List samples;

  final int channels;
  final int sampleRate;

  /// Frames the C ring dropped because the drain fell behind. Nonzero
  /// means the take is DAMAGED and the user must be told — a silently
  /// shortened file would drift against the picture and look like a sync
  /// bug forever after.
  final int droppedFrames;

  /// Which microphone it is of.
  final TakeMicrophone microphone;

  /// Samples per channel.
  int get length => channels <= 0 ? 0 : samples.length ~/ channels;
}

/// Which microphone a take is of, beside the one the settings name.
enum TakeMicrophone {
  /// That one, all through.
  asChosen,

  /// The system default, from the start or from where that one went: the
  /// take is whole, and sounds of another microphone.
  standIn,

  /// None, from where that one went: the take stops there.
  gone,
}

/// The guide-voice recorder (AUDIO-PRO R5): drains the C capture ring on a
/// timer and accumulates the take in Dart memory.
///
/// The split of responsibilities mirrors playback: the realtime side (the
/// capture callback) only copies into a preallocated ring; THIS class is
/// the control side, and its timer can be late by tens of milliseconds
/// without loss because the ring holds seconds.
///
/// Absence is graceful: no native binary means [start] returns 0 and the
/// record button reports rather than crashes.
class AudioRecorder {
  AudioRecorder({QaAudioDevice? device}) : _device = device;

  final QaAudioDevice? _device;

  /// Live tap (REC1-C): every drained chunk (interleaved float32, the
  /// device's own channel count) also lands here — the growing-waveform
  /// preview folds peaks from it. The take itself is unaffected.
  void Function(Float32List interleaved, int channels)? onChunk;

  Timer? _timer;
  Pointer<Float>? _scratch;
  int _scratchFloats = 0;
  final List<Float32List> _chunks = [];
  int _channels = 0;
  int _sampleRate = 0;
  TakeMicrophone _microphone = TakeMicrophone.asChosen;

  /// The capture's line through its stair — the playback's own reading
  /// ([DeviceClockLine]), so the two clocks a take is placed by are read
  /// alike ([capturedAt]).
  final DeviceClockLine _line = DeviceClockLine();

  bool get isRecording => _timer != null;

  /// The rate the take is delivered at — what [start] returned.
  int get sampleRate => _sampleRate;

  /// What the microphone holds of its own before it hands it over
  /// ([QaAudioDevice.captureLatencySamples]); 0 with nothing recording.
  int get latencySamples =>
      isRecording ? (_device?.captureLatencySamples ?? 0) : 0;

  /// Starts capturing at [sampleRate] (the project rate — what lands in
  /// the chunks needs no conform). Returns the delivered rate, or 0 when
  /// the device could not open (no binary, no microphone, no permission).
  ///
  /// [deviceName] is the microphone the settings name, or null for the
  /// system default, which stands in for one that is not there
  /// ([QaAudioDevice.captureStart]).
  int start({
    required int sampleRate,
    bool useNullBackend = false,
    String? deviceName,
  }) {
    final device = _device;
    if (device == null || isRecording || device.captureIsOpen) {
      return 0;
    }
    final rate = device.captureStart(
      sampleRate: sampleRate,
      useNullBackend: useNullBackend,
      deviceName: deviceName,
    );
    if (rate == 0) {
      return 0;
    }
    _channels = device.captureChannels;
    _sampleRate = rate;
    _line.arm(deviceRate: rate, carriesFor: device.captureLatencySamples);
    _chunks.clear();
    _microphone = TakeMicrophone.asChosen;
    // One second of scratch: far more than a 30 ms drain ever needs, so
    // the inner loop below almost always finishes in one read.
    _scratchFloats = rate * (_channels <= 0 ? 1 : _channels);
    _scratch = calloc<Float>(_scratchFloats);
    _timer = Timer.periodic(const Duration(milliseconds: 30), (_) => _drain());
    return rate;
  }

  void _drain() {
    final device = _device;
    final scratch = _scratch;
    if (device == null || scratch == null) {
      return;
    }
    if (!device.captureIsOpen) {
      _microphone = TakeMicrophone.gone;
    } else if (device.captureStandsIn) {
      _microphone = TakeMicrophone.standIn;
    }
    while (true) {
      final got = device.captureRead(scratch, _scratchFloats);
      if (got <= 0) {
        return;
      }
      final chunk = Float32List.fromList(scratch.asTypedList(got));
      _chunks.add(chunk);
      onChunk?.call(chunk, _channels);
    }
  }

  /// How many frames the microphone had taken in at [atMicros], on the
  /// device clock (`QaAudioDevice.clockNowMicros`): those the ring had been
  /// given by then, on the capture's line, and those still in the device's
  /// own buffer ([QaAudioDevice.captureLatencySamples]) — the take's sample
  /// at that moment. Null with no capture running, or before its first
  /// callback.
  int? capturedAt(int atMicros) {
    final device = _device;
    if (device == null || !isRecording) {
      return null;
    }
    final clock = device.readCaptureClock();
    final point = clock.point;
    if (point == null) {
      return null;
    }
    return _line.read((
          point: point,
          stairSamples: clock.stairSamples,
          nowMicros: atMicros,
        )) +
        device.captureLatencySamples;
  }

  /// Stops the take and returns it, or null when nothing was recording.
  /// The tail still in the ring is drained BEFORE the device closes, so
  /// the last word of a line is not cut off.
  AudioRecording? stop() {
    final device = _device;
    if (device == null || !isRecording) {
      return null;
    }
    _timer?.cancel();
    _timer = null;
    _drain();
    final droppedFrames = device.captureDroppedFrames;
    device.captureStop();
    final scratch = _scratch;
    if (scratch != null) {
      calloc.free(scratch);
      _scratch = null;
    }

    var total = 0;
    for (final chunk in _chunks) {
      total += chunk.length;
    }
    final samples = Float32List(total);
    var cursor = 0;
    for (final chunk in _chunks) {
      samples.setRange(cursor, cursor + chunk.length, chunk);
      cursor += chunk.length;
    }
    _chunks.clear();
    return AudioRecording(
      samples: samples,
      channels: _channels,
      sampleRate: _sampleRate,
      droppedFrames: droppedFrames,
      microphone: _microphone,
    );
  }

  /// Abandons an in-progress take (project closing, session disposal).
  void dispose() {
    if (isRecording) {
      stop();
    }
  }
}

/// Why a record press did (or did not) arm (REC1-B) — the button phrases
/// each refusal differently, so a bool is not enough.
enum VoiceRecordStartResult {
  started,
  alreadyRecording,

  /// The app's own consent is off (I-133) — nothing was opened.
  notAllowed,

  /// The device would not open (no binary, no microphone, no OS grant).
  deviceFailed,
}
