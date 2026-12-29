// The engine's Rust library carries the device (rust/src/lib.rs,
// native/audio_device), and its names are found in that code asset — no
// library opened, no path named, the same functions in every isolate
// (connection-round-checklist H, 관제 2026-11-08 07:26 ⓐ: the binding and
// the C's going are one landing).
@DefaultAsset(gpuEngineAsset)
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../core/on_a_worker.dart';
import '../services/flutter_test_run.dart';
import '../services/audio/audio_mixer_reference.dart';
import 'gpu_engine_asset.dart';
import 'qa_audio_native.dart';

@Native<Int32 Function(Int32, Int32, Int32, Pointer<Utf8>)>(
  symbol: 'qa_audio_device_open_on',
)
external int _open(
  int sampleRate,
  int channels,
  int backend,
  Pointer<Utf8> name,
);

@Native<Void Function(Int32)>(symbol: 'qa_audio_null_headset')
external void _nullHeadset(int state);

@Native<Int32 Function(Int32, Int32)>(symbol: 'qa_audio_device_count')
external int _deviceCount(int kind, int backend);

@Native<Int32 Function(Int32, Int32, Pointer<Utf8>, Int32, Pointer<Int32>)>(
  symbol: 'qa_audio_device_describe',
)
external int _deviceDescribe(
  int kind,
  int index,
  Pointer<Utf8> name,
  int capacity,
  Pointer<Int32> isDefault,
);

@Native<Void Function()>(symbol: 'qa_audio_device_close')
external void _close();

@Native<Int32 Function()>(symbol: 'qa_audio_device_is_open')
external int _isOpen();

@Native<Int32 Function()>(symbol: 'qa_audio_device_sample_rate')
external int _sampleRate();

@Native<Int32 Function()>(symbol: 'qa_audio_device_channels')
external int _channels();

@Native<Int64 Function()>(symbol: 'qa_audio_device_latency_samples')
external int _latency();

@Native<
  Int32 Function(
    Pointer<QaAudioClipStruct>,
    Int32,
    Pointer<QaAudioSourceStruct>,
    Int32,
    Pointer<QaAudioEnvelopeKeyStruct>,
    Int32,
  )
>(symbol: 'qa_audio_device_set_schedule')
external int _setSchedule(
  Pointer<QaAudioClipStruct> clips,
  int clipCount,
  Pointer<QaAudioSourceStruct> sources,
  int sourceCount,
  Pointer<QaAudioEnvelopeKeyStruct> keys,
  int keyCount,
);

@Native<Pointer<Float> Function(Int64)>(symbol: 'qa_audio_buffer_new')
external Pointer<Float> _bufferNew(int floats);

@Native<Void Function(Pointer<Void>)>(symbol: 'qa_audio_buffer_release')
external void _bufferRelease(Pointer<Void> samples);

@Native<Pointer<Float> Function(Pointer<Float>)>(
  symbol: 'qa_audio_buffer_retain',
  isLeaf: true,
)
external Pointer<Float> _bufferRetain(Pointer<Float> samples);

@Native<Int32 Function(Pointer<Float>)>(
  symbol: 'qa_audio_buffer_holds',
  isLeaf: true,
)
external int _bufferHolds(Pointer<Float> samples);

@Native<Int32 Function(Int64, Int64, Int32, Int64)>(
  symbol: 'qa_audio_device_play',
)
external int _play(int start, int stop, int looping, int lead);

@Native<Void Function()>(symbol: 'qa_audio_device_stop')
external void _stop();

@Native<Void Function(Int32)>(symbol: 'qa_audio_device_stop_run')
external void _stopRun(int run);

@Native<Int32 Function()>(symbol: 'qa_audio_device_is_playing')
external int _isPlaying();

@Native<Int64 Function()>(symbol: 'qa_audio_device_position')
external int _position();

@Native<Void Function(Int64)>(symbol: 'qa_audio_device_seek')
external void _seek(int sample);

@Native<Int32 Function(Pointer<Int64>)>(symbol: 'qa_audio_device_clock')
external int _clock(Pointer<Int64> out2);

@Native<Int64 Function()>(symbol: 'qa_audio_clock_now_us')
external int _clockNow();

@Native<Double Function(Int32)>(symbol: 'qa_audio_device_peak')
external double _peak(int channel);

@Native<Int32 Function(Int32, Int32, Pointer<Utf8>)>(
  symbol: 'qa_audio_capture_start_on',
)
external int _captureStart(int sampleRate, int backend, Pointer<Utf8> name);

@Native<Int32 Function(Pointer<Float>, Int32)>(symbol: 'qa_audio_capture_read')
external int _captureRead(Pointer<Float> out, int maxFloats);

@Native<Void Function()>(symbol: 'qa_audio_capture_stop')
external void _captureStop();

@Native<Int32 Function()>(symbol: 'qa_audio_capture_is_open')
external int _captureIsOpen();

@Native<Int32 Function()>(symbol: 'qa_audio_capture_stands_in')
external int _captureStandsIn();

@Native<Int32 Function()>(symbol: 'qa_audio_capture_channels')
external int _captureChannels();

@Native<Int64 Function()>(symbol: 'qa_audio_capture_dropped_frames')
external int _captureDroppedFrames();

@Native<Int64 Function()>(symbol: 'qa_audio_capture_latency_samples')
external int _captureLatency();

@Native<Int64 Function()>(symbol: 'qa_audio_capture_frames')
external int _captureFrames();

@Native<Int32 Function(Pointer<Int64>)>(symbol: 'qa_audio_capture_clock')
external int _captureClock(Pointer<Int64> out2);

/// What fills the device's buffers on a worker: where a buffer comes from,
/// and where it goes back when the work it was for fails.
typedef AudioBufferHands = ({
  Pointer<Float> Function(int floats) make,
  void Function(Pointer<Float> samples) release,
});

/// The device's buffer maker and release, in whichever isolate asks — the
/// same functions every isolate's [QaAudioDevice.adoptSamples] finalizes
/// with, so a worker's buffer is one the adopting isolate lets go of. Its
/// [make] throws when the memory is not there, failing the work it was for
/// whole. ↩️Their addresses were sent from the adopting isolate, whose
/// loader alone was sure to have opened the binary they belonged to.
AudioBufferHands audioBuffersHere() => (
  make: (floats) {
    final samples = _bufferNew(floats);
    if (samples == nullptr) {
      throw StateError('qa_audio_buffer_new failed for $floats floats');
    }
    return samples;
  },
  release: (samples) => _bufferRelease(samples.cast()),
);

/// The output device and the transport (audio program 2C).
///
/// This is where "audio is the master clock" stops being a design note.
/// [positionSamples] counts samples HANDED TO THE DEVICE, so it advances
/// only when audio actually leaves — it cannot run ahead of what is heard,
/// which a free-running timer can and does.
///
/// Dart's whole job here is upload, transport control, and polling. No Dart
/// runs in the callback; that is the rule the realtime thread is built on.
///
/// Absence is graceful: no binary, or a device that refuses to open,
/// leaves [isOpen] false and the caller on its existing path. Silence is
/// never an acceptable outcome for audio.
final class QaAudioDevice {
  QaAudioDevice._();

  static QaAudioDevice? _instance;
  static bool _tried = false;

  static void debugResetForTests() {
    _instance = null;
    _tried = false;
  }

  /// The device, or null when the engine disagrees about the audio struct
  /// layout.
  ///
  /// That check matters more here than anywhere else: this class hands
  /// [QaAudioClipStruct] and friends — declared next door in
  /// `qa_audio_native.dart` — straight to the engine on the path that
  /// reaches a real speaker. Until the AUDIO-PRO ABI consolidation it was
  /// the one loader with NO gate at all, so a layout change would have
  /// stood the verification mixer down correctly while the device kept
  /// pushing misread fields at someone's headphones.
  static QaAudioDevice? get instance {
    if (!_tried) {
      _tried = true;
      _instance = qaAudioStructLayoutsMatch() ? QaAudioDevice._() : null;
    }
    return _instance;
  }

  /// The buffers [newSamples] made, by the list that is their samples.
  final Expando<Pointer<Float>> _made = Expando<Pointer<Float>>(
    'device buffers',
  );

  /// Where [clockPoint] has the native side write its two numbers. One
  /// block for the life of the binding: the clock is read every tick.
  late final Pointer<Int64> _clockOut = calloc<Int64>(2);

  /// Where [readCaptureClock] has the native side write its two numbers.
  late final Pointer<Int64> _captureClockOut = calloc<Int64>(2);

  /// Opens the output device, returning its ACTUAL sample rate (0 = the
  /// device could not be opened).
  ///
  /// The rate comes back rather than being assumed because a device may
  /// refuse the one asked for, and conforming to a rate the device is not
  /// running at would put every sound at the wrong speed.
  ///
  /// [useNullBackend] runs the null device: a real callback on a real
  /// thread with no hardware. That is how the transport is exercised on a
  /// CI runner with no sound card.
  ///
  /// [deviceName] is the output the settings name, or null for the system
  /// default (AUDIO-PRO R4). 🚨Where it is not there, or will not open, the
  /// default stands in for it — never silence — and so it does when it is
  /// taken away while it is open; it goes back to it once it is there again,
  /// between two runs. The engine's one rule
  /// (`on_the_chosen_or_the_default`), of the microphone too. ↩️Dart looked
  /// the name up and opened again on the default itself, in three places,
  /// and an output already open when it went stayed open and dead: nothing
  /// played (유저 2026-12-30).
  int open({
    int sampleRate = 48000,
    int channels = 2,
    bool useNullBackend = false,
    String? deviceName,
  }) {
    _onNullBackend |= useNullBackend;
    // An open device answers its rate and opens nothing.
    final opens = !isOpen;
    final opened = _named(
      deviceName,
      (name) => _open(sampleRate, channels, useNullBackend ? 1 : 0, name),
    );
    if (opens && opened > 0) {
      _openedAtRate = sampleRate;
      _openedFor = deviceName;
      _stands = false;
    }
    return opened;
  }

  /// [name] as a door takes it, null for none, for as long as [call] runs.
  static int _named(String? name, int Function(Pointer<Utf8> name) call) {
    final text = name?.toNativeUtf8(allocator: calloc);
    try {
      return call(text ?? nullptr);
    } finally {
      if (text != null) {
        calloc.free(text);
      }
    }
  }

  /// The null backend's second device, [debugNullHeadsetName] by name: taken
  /// away, connected, or connected and standing still — its clock with it.
  /// What is open on it loses its device as it goes.
  void debugNullHeadset({required bool connected, bool still = false}) =>
      _nullHeadset(connected ? (still ? 2 : 1) : 0);

  static const String debugNullHeadsetName = 'NULL Headset';

  /// Whether this device has been opened on the null backend — a bench's,
  /// never the program's — so every open after it is on the null backend
  /// too ([openAudioOutput]): 🚨a bench that hands a transport its null
  /// device has it opened again AHEAD, by the program's own road
  /// ([openAudioOutputAhead]), and that road must not find the speakers.
  bool _onNullBackend = false;

  /// Enumerates output ([capture] false) or input devices, by the names
  /// [open] and [captureStart] take. Empty on any failure —
  /// callers fall back to the system default, never crash a picker.
  List<({String name, bool isDefault})> devicesOf({
    required bool capture,
    bool useNullBackend = false,
  }) {
    final kind = capture ? 1 : 0;
    final count = _deviceCount(kind, useNullBackend ? 1 : 0);
    if (count <= 0) {
      return const [];
    }
    final nameBuffer = calloc<Uint8>(256);
    final isDefaultOut = calloc<Int32>();
    try {
      final devices = <({String name, bool isDefault})>[];
      for (var index = 0; index < count; index += 1) {
        final length = _deviceDescribe(
          kind,
          index,
          nameBuffer.cast<Utf8>(),
          256,
          isDefaultOut,
        );
        if (length < 0) {
          continue;
        }
        devices.add(
          (
            name: nameBuffer.cast<Utf8>().toDartString(),
            isDefault: isDefaultOut.value != 0,
          ),
        );
      }
      return devices;
    } finally {
      calloc.free(isDefaultOut);
      calloc.free(nameBuffer);
    }
  }

  void close() => _close();
  bool get isOpen => _isOpen() != 0;

  /// The output setting this device was opened for ([open]) — a name,
  /// or null for the system default — while [isOpen]. An unattached name
  /// opens the default and is still what it was opened for, so a changed
  /// setting is told by this, whoever opened it: ↩️the transport kept a copy
  /// of its own, and a device the scrubber or a cue had opened under a named
  /// setting read to it as one to reopen.
  String? get openedFor => _openedFor;
  String? _openedFor;

  /// The output as it is open is there, plays, and hands nothing
  /// (`HeardOnTheDevice.standsStill`): the next open ahead closes it and
  /// opens it again, whatever it is open for ([openAudioOutputAhead]).
  void takenToStand() => _stands = true;
  bool _stands = false;

  /// The rate this device was asked to open at ([open]), while [isOpen] —
  /// the rate a run's sound was conformed at, which an arm opens it at again
  /// when it is another (`armAudioOutput`). Asked, not got: a backend that
  /// gave another would otherwise be opened again at every arm.
  int? get openedAtRate => _openedAtRate;
  int? _openedAtRate;

  /// Whether the output is being opened off this thread
  /// ([openAudioOutputAhead]) — what an arm answers 「coming」 for
  /// (`OutputComing`), rather than open it here again and wait for the
  /// worker's open to let go of the device.
  bool get isOpening => _opening != null;

  /// The open under way off this thread, while [isOpening] — what a run
  /// that waits for its output hears it come by.
  Future<void>? get opening => _opening;
  Future<void>? _opening;

  /// Who keeps the output open: a session's transport from when it opens it
  /// ahead — as its project opens (play-press-first-frame-stall-Q2 a) — or
  /// first plays on it, and a cue while it sounds. ↩️Each transport closed
  /// it as it went, under every other open project's next play.
  final Set<Object> _keepers = {};

  void keep(Object keeper) => _keepers.add(keeper);

  /// [keeper] lets go, and the output closes once nobody keeps it — after
  /// an open under way, which would otherwise leave it open and unkept.
  void letGo(Object keeper) {
    _keepers.remove(keeper);
    final opening = _opening;
    if (opening == null) {
      _closeUnkept();
    } else {
      unawaited(opening.whenComplete(_closeUnkept));
    }
  }

  void _closeUnkept() {
    if (_keepers.isEmpty && isOpen) {
      stop();
      close();
    }
  }

  int get sampleRate => _sampleRate();
  int get channels => _channels();

  /// The device's reported output latency in samples — how far ahead of
  /// what is heard the buffer runs, and therefore how much the picture has
  /// to be pulled forward. What this cannot account for is the residual
  /// the user's A/V offset removes.
  int get latencySamples => _latency();

  /// [floats] samples in a buffer of the device's own, which a schedule
  /// plays where it lies ([setSchedule]) — let go when the list goes. Null
  /// when the memory is not there.
  Float32List? newSamples(int floats) {
    final pointer = _bufferNew(floats);
    return pointer == nullptr ? null : _listOver(pointer, floats);
  }

  /// The [floats] samples a worker made with [audioBuffersHere] and filled, at
  /// [address] — the list over them, holding them as if [newSamples] had
  /// made them here: the worker's hold is the list's now.
  Float32List adoptSamples(int address, int floats) =>
      _listOver(Pointer<Float>.fromAddress(address), floats);

  /// [work] given the buffer [samples] lie in, held until [work] is done —
  /// so a worker reads them where they lie instead of having them copied
  /// into its message. Null for samples [newSamples] did not make: [work]
  /// sends those itself.
  ///
  /// The hold is taken and let go here, around [work], and nowhere else: a
  /// worker that read the buffer has finished with it by the time its
  /// future answers, whether it answers with a result or an error.
  Future<T> lendToAWorker<T>(
    Float32List samples,
    Future<T> Function(({int address, int floats})? lent) work,
  ) async {
    final made = _made[samples];
    if (made == null || _bufferRetain(made) == nullptr) {
      return work(null);
    }
    try {
      return await work((address: made.address, floats: samples.length));
    } finally {
      _bufferRelease(made.cast());
    }
  }

  /// The list over the buffer at [pointer], holding it until the list goes.
  Float32List _listOver(Pointer<Float> pointer, int floats) {
    final samples = pointer.asTypedList(
      floats,
      finalizer: Native.addressOf<NativeFinalizerFunction>(_bufferRelease),
      token: pointer.cast(),
    );
    _made[samples] = pointer;
    return samples;
  }

  /// How many hold the buffer [samples] lie in — the list that made them,
  /// and each source of a schedule that plays them. -1 for a list
  /// [newSamples] did not make.
  int debugHoldsOf(Float32List samples) {
    final made = _made[samples];
    return made == null ? -1 : _bufferHolds(made);
  }

  /// Uploads the schedule — legal at ANY time (AUDIO-PRO R3): the engine builds
  /// the replacement in a standby slot and flips atomically, so a swap
  /// during playback is heard within one mixed block, with the old arrays
  /// freed only after the callback provably abandoned them.
  ///
  /// 🚨THE SCHEDULE NAMES THE DEVICE'S OWN PCM; IT COPIES NONE OF IT
  /// (play-press-first-frame-stall, 10-15). Samples [newSamples] made are
  /// played where they lie, and the slot that plays them holds them past
  /// their list. Any other list is copied into a buffer made for this
  /// schedule alone — the callback must never chase a pointer into
  /// Dart-managed memory, nor one whose life nobody holds. ↩️Every upload
  /// flattened ALL the PCM into one block here, and the C copied the block
  /// again (🔬33ms on the AMMI OP press). False uploads nothing: the old
  /// schedule plays on.
  bool setSchedule({
    required List<AudioMixClip> clips,
    required List<AudioMixSource> sources,
  }) {
    // The clips' envelopes flatten into one shared key array, exactly as
    // the mixer FFI does — one scope builds that whole layout for both
    // paths.
    final arrays = QaAudioScheduleArrays(clips, sources);
    final holds = <Pointer<Float>>[];
    try {
      for (var index = 0; index < sources.length; index += 1) {
        final source = sources[index];
        final played = _playedFrom(source.samples, holds);
        if (played == null) {
          return false;
        }
        arrays.writeSource(index, source, played);
      }
      return _setSchedule(
            arrays.clipArray,
            clips.length,
            arrays.sourceArray,
            sources.length,
            arrays.envelopeArray,
            arrays.envelopeTotal,
          ) !=
          0;
    } finally {
      // The slot holds what it plays; this call's holds were its own.
      for (final hold in holds) {
        _bufferRelease(hold.cast());
      }
      arrays.free();
    }
  }

  /// Where the device plays [samples] from — the buffer [newSamples] made
  /// them in, or a copy made for this call — held for the call in [holds].
  /// Null when the memory for a copy is not there.
  ///
  /// ⚠️A made list that goes takes its maker's hold with it, so the call
  /// takes a hold of its own, and the buffer lives until the slot holds
  /// it. The list cannot go before that hold lands: [setSchedule] reads
  /// it again after this, writing its source.
  Pointer<Float>? _playedFrom(
    Float32List samples,
    List<Pointer<Float>> holds,
  ) {
    if (samples.isEmpty) {
      return nullptr;
    }
    final made = _made[samples];
    if (made != null && _bufferRetain(made) != nullptr) {
      holds.add(made);
      return made;
    }
    final copy = _bufferNew(samples.length);
    if (copy == nullptr) {
      return null;
    }
    holds.add(copy);
    copy.asTypedList(samples.length).setAll(0, samples);
    return copy;
  }

  /// Starts at [startSample], [leadSamples] of silence ahead of it — handed
  /// and counted like any sample, so [positionSamples] starts that far
  /// before [startSample] (`HeardOnTheDevice.leadFor` has why). [stopSample]
  /// is exclusive; pass a value at or below the start for "no end". A loop
  /// wraps to [startSample]: the lead is its first lap's alone.
  ///
  /// Returns the RUN it starts — a number no earlier run on this device
  /// had, never 0 — or 0 when the device is not open: what the player
  /// hands [stopRun] at its end.
  int play({
    required int startSample,
    int stopSample = -1,
    bool looping = false,
    int leadSamples = 0,
  }) => _play(startSample, stopSample, looping ? 1 : 0, leadSamples);

  /// Silence, whoever's run plays — what the arm that takes the device for
  /// a new run does (`armAudioOutput`).
  void stop() => _stop();

  /// A player's own end: silence, unless ANOTHER run than [run] (its
  /// [play]'s) holds the device — a sound this player did not start plays
  /// on. A device playing nothing is stopped as [stop] stops it. Every
  /// player's end goes through here (the transport, the viewer, the
  /// scrubber, the recorder's cues).
  void stopRun(int run) => _stopRun(run);
  bool get isPlaying => _isPlaying() != 0;

  /// Samples handed to the device — **the clock**. The picture reads this
  /// and shows whatever frame it lands in; when rendering falls behind,
  /// frames are dropped rather than the sound being made to wait.
  ///
  /// ⚠️A STAIR: it climbs one audio callback at a time. Between two
  /// callbacks it says what was handed at the last one, and the device has
  /// gone on playing since — see [clockPoint] for the line through it.
  int get positionSamples => _position();

  /// The latest point of the clock's LINE: the samples that had been
  /// handed when a callback returned, and when that callback was asked, in
  /// microseconds on [clockNowMicros]'s clock. Null when no callback has
  /// spoken since the transport was last armed — then there is only the
  /// stair ([positionSamples]).
  ({int positionSamples, int atMicros})? get clockPoint =>
      _clock(_clockOut) == 0
      ? null
      : (positionSamples: _clockOut[0], atMicros: _clockOut[1]);

  /// The time now on the clock [clockPoint] is stamped with — monotonic,
  /// and no other clock's.
  int get clockNowMicros => _clockNow();

  /// The clock, read in the ONE order that makes sense of it: the point
  /// first, then the stair — which can then only stand at its point or past
  /// it — then the time, which can then only be after both. Read the other
  /// way round, a callback landing between the reads puts the point past
  /// the stair, and a looping device's stair a lap behind it.
  ({
    ({int positionSamples, int atMicros})? point,
    int stairSamples,
    int nowMicros,
  })
  readClock() {
    final point = clockPoint;
    return (point: point, stairSamples: _position(), nowMicros: _clockNow());
  }

  /// Moves the transport without restarting anything. Because the mixer
  /// builds a mix rather than starting clips, a seek is just a change of
  /// where the next block is read from.
  void seek(int sample) => _seek(sample);

  /// The last mixed block's PRE-CLIP bus peak (0 = left, 1 = right; mono
  /// mirrors left) — the level meter's feed (AUDIO-PRO R2). A value past
  /// 1.0 means the output stage is clipping, which is exactly what the
  /// meter exists to make visible.
  double peakFor(int channel) => _peak(channel);

  /// Both sides of [peakFor] as a level meter reads them — silence while
  /// the device is not open. One read for the canvas's transport and the
  /// viewer's sound (F-71-Q3), which play out of this one device.
  ({double left, double right}) get meterPeaks =>
      isOpen ? (left: peakFor(0), right: peakFor(1)) : (left: 0, right: 0);

  /// Opens the capture device and starts delivering into the engine's ring
  /// (AUDIO-PRO R5). Returns the delivered sample rate ([sampleRate], or the
  /// device's own rate when it refuses that one) or 0 on failure, which on
  /// mobile/macOS includes "no microphone permission". Channels are the
  /// device's own — read [captureChannels] after a successful start.
  ///
  /// Independent of the playback device: recording runs DURING playback.
  ///
  /// [deviceName] is the microphone the settings name, as [open]'s: the
  /// default stands in for one that is not there, and for one taken away
  /// under a take, which goes on counting.
  int captureStart({
    required int sampleRate,
    bool useNullBackend = false,
    String? deviceName,
  }) => _named(
    deviceName,
    (name) => _captureStart(sampleRate, useNullBackend ? 1 : 0, name),
  );

  /// Drains up to [maxFloats] captured floats into [out], returning how
  /// many were copied. Call from a timer while recording, and once more
  /// before [captureStop] for the tail.
  int captureRead(Pointer<Float> out, int maxFloats) =>
      _captureRead(out, maxFloats);

  void captureStop() => _captureStop();
  bool get captureIsOpen => _captureIsOpen() != 0;

  /// Whether the system default stands in for the microphone named
  /// ([captureStart]): it was not there, or it went under the take.
  bool get captureStandsIn => _captureStandsIn() != 0;

  int get captureChannels => _captureChannels();

  /// Frames the ring dropped because the drain fell behind. Nonzero means
  /// the take is damaged — say so, never save a silently shortened file.
  int get captureDroppedFrames => _captureDroppedFrames();

  /// The capture path's own buffering in samples (typically 10-30 ms).
  int get captureLatencySamples => _captureLatency();

  /// The capture's clock, read in [readClock]'s order — the latest
  /// callback's word (the frames the ring had been given when it returned,
  /// and when it was asked, on [clockNowMicros]'s clock; null before the
  /// capture's first callback), then the frames given as they stand, then
  /// the time. The playback's shape, so the two lines are read alike.
  ({
    ({int positionSamples, int atMicros})? point,
    int stairSamples,
    int nowMicros,
  })
  readCaptureClock() {
    final point = _captureClock(_captureClockOut) == 0
        ? null
        : (
            positionSamples: _captureClockOut[0],
            atMicros: _captureClockOut[1],
          );
    return (
      point: point,
      stairSamples: _captureFrames(),
      nowMicros: _clockNow(),
    );
  }
}

/// The device, unless a widget test is asking.
///
/// 🚨★★★**A WIDGET TEST NEVER TOUCHES THE HARDWARE.** `flutter_tester`
/// runs on a developer's machine with speakers attached, and every audio
/// path here can reach them — so the paths take their device through this
/// rather than through [QaAudioDevice.instance] directly.
///
/// ⚠️Written down once when the media viewer became the FOURTH caller
/// (2026-09-08). The transport, the scrubber and the Preferences device
/// list had each spelled the same `FLUTTER_TEST` check out, and the viewer
/// was written WITHOUT one — which is how it was found: a widget test
/// opened a real output and reported that sound was playing.
///
/// ⛔It is not a resolver a caller may skip 「just this once」. A path that
/// wants a device for a reason of its own still comes through here and
/// gets null under test; the injectable `resolveDevice` seams stay, and
/// they exist so a test can hand in a FAKE, never so one can reach the
/// real thing.
///
/// ↩️It was `audioOutputUnlessTesting` until the microphone came through
/// it too (2026-10-23, board `capture-spells-out-its-own-test-gate`): the
/// input meter and the recorder take the same device and spelled the same
/// check out three times. One device, both directions, one question.
QaAudioDevice? audioDeviceUnlessTesting() =>
    underFlutterTest ? null : QaAudioDevice.instance;

/// Opens the closed [device] on the output named [preferredName], or on the
/// system default in its place ([QaAudioDevice.open]) — true when the device
/// is open afterwards, for [preferredName] ([QaAudioDevice.openedFor]).
///
/// One sequence for every caller that opens a speaker — the shared arm
/// (`armAudioOutput`: the transport, the scrubber, the viewer), the
/// recording cue and the open ahead ([openAudioOutputAhead]) — which differ
/// only in the rate, the channel count and where the name comes from.
///
/// On the null backend where [device] has been on it — a worker's device
/// told so by the open that hands it the work ([openAudioOutputAhead]).
bool openAudioOutput(
  QaAudioDevice device, {
  required int sampleRate,
  required String? preferredName,
  int channels = 2,
}) =>
    device.open(
      sampleRate: sampleRate,
      channels: channels,
      deviceName: preferredName,
      useNullBackend: device._onNullBackend,
    ) >
    0;

/// [openAudioOutput] on a worker, off the thread that draws — after closing
/// [device] there when it is open for another output
/// (play-press-first-frame-stall-Q1, 유저 10-15: 「프로젝트를 열면 미리
/// 연다(UI 스레드 밖에서)」 — a first play's open held the UI thread for
/// 63–272 ms). The device is one per process, so the output a worker opens
/// is the one this isolate's [device] finds open.
///
/// One at a time: an open asked for while one is under way follows it, and
/// an output already open for [preferredName] is left as it is — at any
/// rate, unless [atThatRate]: an arm's, for a run whose sound was conformed
/// at [sampleRate] (`armAudioOutput`) — or the clock of it stands
/// ([QaAudioDevice.takenToStand]). Ahead of a run the output is opened
/// for the setting; only the run says what rate it plays at, and a tab
/// opened at another rate would otherwise open it again for nothing.
Future<void> openAudioOutputAhead(
  QaAudioDevice device, {
  required int sampleRate,
  required String? preferredName,
  bool atThatRate = false,
}) {
  final underWay = device._opening ?? Future<void>.value();
  final opening = underWay.then(
    (_) => _openAhead(
      device,
      sampleRate: sampleRate,
      preferredName: preferredName,
      atThatRate: atThatRate,
    ),
  );
  device._opening = opening;
  return opening.whenComplete(() {
    if (identical(device._opening, opening)) {
      device._opening = null;
    }
  });
}

Future<void> _openAhead(
  QaAudioDevice device, {
  required int sampleRate,
  required String? preferredName,
  required bool atThatRate,
}) async {
  if (device.isOpen &&
      !device._stands &&
      device._openedFor == preferredName &&
      (!atThatRate || device._openedAtRate == sampleRate)) {
    return;
  }
  final reopen = device.isOpen;
  // A worker's device is its own, so it is told the one fact a bench's
  // device carries ([QaAudioDevice._onNullBackend]).
  final onTheNullBackend = device._onNullBackend;
  bool opened;
  try {
    opened = await onAWorker(() {
      final here = QaAudioDevice.instance;
      if (here == null) {
        return false;
      }
      here._onNullBackend = onTheNullBackend;
      if (reopen) {
        here
          ..stop()
          ..close();
      }
      return openAudioOutput(
        here,
        sampleRate: sampleRate,
        preferredName: preferredName,
      );
    });
  } on Object {
    // A worker that could not open it leaves it as one that would not open:
    // closed, and opened on the next arm.
    opened = false;
  }
  if (opened) {
    device
      .._openedFor = preferredName
      .._openedAtRate = sampleRate
      .._stands = false;
  }
}
