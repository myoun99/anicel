import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable, visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart' show GpuPlaceTook, GpuPlaceWhose;

import '../../core/the_newest_kept.dart';
import '../../native/screen_texture.dart';
import 'frame_stats.dart';
import 'measurement_mode.dart';
import 'screen_asked.dart';

/// One frame of a screen, as it went up while the engine was timed: what
/// it took on its way ([ScreenUp]), what its show asked of the engine
/// ([ScreenAsked.last] as it went up) and what each place of the engine
/// took since the frame before it went up (`GpuEngine.took`).
typedef StagedFrame = ({
  ScreenUp up,
  ScreenAsk? asked,
  List<GpuPlaceTook> took,
});

/// One place of the engine over some frames — the frames kept, or one of
/// them: whose time it is, where ([EngineStages.shortPlace]), its
/// microseconds, times and workgroups in all, the most microseconds it
/// took in one frame, and in one time ([GpuPlaceTook.longest]).
typedef StagedPlace = ({
  GpuPlaceWhose whose,
  String place,
  int micros,
  int mostInAFrame,
  int longestOnce,
  int times,
  int groups,
});

/// Where a call was asked of the engine's thread, and what its callers
/// waited for its answer since the switch went on ([GpuPlaceWhose.ask]):
/// how many times, and the longest once.
typedef StagedAsk = ({String place, int times, int longest});

/// What the frames kept say ([EngineStages.summarize]).
@immutable
class EngineStagesSummary {
  const EngineStagesSummary({
    required this.frames,
    required this.wholeMicros,
    required this.places,
    required this.slowest,
    required this.slowestPlaces,
    this.asks = const [],
  });

  /// How many frames it is of.
  final int frames;

  /// Their draw, finish and show in all.
  final int wholeMicros;

  /// Every place that took anything, the one that took most first.
  final List<StagedPlace> places;

  /// The frame that took longest from its draw to being up, and its places,
  /// the one that took most first.
  final StagedFrame slowest;
  final List<StagedPlace> slowestPlaces;

  /// Every place a call was asked of the engine's thread since the switch
  /// went on, the one whose callers waited longest once first: no frame's
  /// work, and not of the frames kept ([EngineStages.asks]).
  final List<StagedAsk> asks;

  /// What the GPU took of them, and what the engine's thread did.
  int get gpuMicros => microsOf(places, whose: GpuPlaceWhose.gpu);
  int get cpuMicros => microsOf(places, whose: GpuPlaceWhose.cpu);

  /// [places]' microseconds in all, of [whose].
  static int microsOf(
    List<StagedPlace> places, {
    required GpuPlaceWhose whose,
  }) => places
      .where((place) => place.whose == whose)
      .fold(0, (sum, place) => sum + place.micros);
}

/// 🔬THE ENGINE'S WORK, PLACE BY PLACE, FRAME BY FRAME (Settings ▸ Debug ▸
/// Engine Stages): while the switch is on, each screen's engine is timed
/// ([ScreenTexture.tookAsItWentUp], rust/src/took.rs) and the newest
/// frames are kept with what each place of the engine took of them — the
/// bodies on its thread, and each submit on the GPU. The frame statistics
/// show them under their own lines ([lines]).
///
/// 🗣️유저 2026-11-22, a Galaxy Tab out of this machine's reach, build 1098
/// (card the-galaxy-tab-canvas-went-slow-on-build-1095): 「팬줌똑같이느리고
/// 획 빨라졋는데 스트로크 첫부분 항상멈칫하고 긋는도중에도 한번씩 멈춤해 …
/// 근본적으로 해결하고있는거맞아?」 — the readout's `finish` was one number
/// for the kernels, the copy onto the window's image and the wait for that
/// image, and a stall of one frame stood in a p95. The slowest frame kept
/// is told whole, by its own places ([EngineStagesSummary.slowest]).
///
/// 🚨A timed engine waits for nothing to be timed (rust/src/took.rs): a
/// submit's GPU time is the GPU's own clock's, read once written, where
/// the device has one ([GpuEngine.clocked]) — and none is shown where it
/// has not ([lines]). ↩️Till 2026-11-23 each submit was waited out where
/// it was made, and a timed engine's frames were the sum of their parts.
abstract final class EngineStages {
  /// How many frames are kept, the newest: seconds of them at a screen's
  /// rate, and a stroke's worth.
  @visibleForTesting
  static const int framesKept = 120;

  /// How many places the readout names of the frames kept, and of the
  /// slowest.
  @visibleForTesting
  static const int placesShown = 8;
  @visibleForTesting
  static const int slowestPlacesShown = 6;

  static final List<StagedFrame> _frames = <StagedFrame>[];
  static bool _installed = false;

  /// How many places of asks the readout names, the longest waited first.
  @visibleForTesting
  static const int asksShown = 6;

  /// How many of the slowest frame's waits its line names.
  @visibleForTesting
  static const int waitsShown = 2;

  /// 🗣️관제 2026-11-25 13:17 (card
  /// the-ui-isolate-still-waits-for-the-gpu-in-places-Q2): what a call
  /// asked of the engine's thread waits for its answer at the most, place
  /// by place — kept since the switch went on, not with the frames: a wait
  /// of seconds is one of a whole session, and a limit on it would cut a
  /// call it was not to.
  static final Map<String, StagedAsk> _asks = <String, StagedAsk>{};

  /// Follows the switch from here on. Once, from `main()`.
  static void install() {
    if (_installed) {
      return;
    }
    _installed = true;
    MeasurementMode.debugWindow.addListener(_onSwitch);
    _onSwitch();
  }

  /// The switch thrown either way begins again: what a timed engine took
  /// before is another window's.
  static void _onSwitch() {
    _frames.clear();
    _asks.clear();
    ScreenTexture.tookAsItWentUp = MeasurementMode.debugWindow.value
        ? wentUp
        : null;
  }

  /// A frame went up as [up] says, the engine's places having taken [took]
  /// since the one before it.
  @visibleForTesting
  static void wentUp(ScreenUp up, List<GpuPlaceTook> took) {
    for (final ask in took) {
      if (ask.whose == GpuPlaceWhose.ask) {
        final before = _asks[ask.place];
        _asks[ask.place] = (
          place: shortPlace(ask.place),
          times: (before?.times ?? 0) + ask.times,
          longest: math.max(before?.longest ?? 0, ask.longest),
        );
      }
    }
    keepTheNewest(
      _frames,
      (up: up, asked: ScreenAsked.last, took: took),
      framesKept,
    );
  }

  /// No frame kept — the debug window's reset, and test hygiene.
  static void forget() {
    _frames.clear();
    _asks.clear();
  }

  /// What the frames kept say, with the asks since the switch went on;
  /// null with no frame.
  static EngineStagesSummary? get summary => _frames.isEmpty
      ? null
      : summarize(
          _frames,
          asks: _asks.values.toList()
            ..sort((a, b) => b.longest.compareTo(a.longest)),
        );

  static int _whole(ScreenUp up) => up.draw + up.finish + up.show;

  /// A place as the readout names it: the engine's file without what every
  /// one of them shares — the path down to `src`, `kernels/` and `.rs` —
  /// and its line: `composite/screen:412`, `platform/android:237`.
  @visibleForTesting
  static String shortPlace(String place) {
    final slashed = place.replaceAll(r'\', '/');
    final from = slashed.lastIndexOf('src/');
    final inSrc = from < 0 ? slashed : slashed.substring(from + 4);
    final area = inSrc.startsWith('kernels/') ? inSrc.substring(8) : inSrc;
    return area.replaceFirst('.rs:', ':');
  }

  /// [frames]' places in all, the one that took most first — none of an
  /// ask: a caller's wait holds the body it waited for, a frame's work
  /// already, and no frame's work of its own.
  static List<StagedPlace> _placesOf(Iterable<StagedFrame> frames) {
    final places = <(GpuPlaceWhose, String), StagedPlace>{};
    for (final frame in frames) {
      // A place's share of this frame — told once a frame, but nothing of
      // the engine's says it could not be told twice.
      final inFrame = <(GpuPlaceWhose, String), int>{};
      for (final took in frame.took) {
        if (took.whose == GpuPlaceWhose.ask) {
          continue;
        }
        final key = (took.whose, took.place);
        inFrame[key] = (inFrame[key] ?? 0) + took.micros;
        final before = places[key];
        places[key] = (
          whose: took.whose,
          place: shortPlace(took.place),
          micros: (before?.micros ?? 0) + took.micros,
          mostInAFrame: before?.mostInAFrame ?? 0,
          longestOnce: math.max(before?.longestOnce ?? 0, took.longest),
          times: (before?.times ?? 0) + took.times,
          groups: (before?.groups ?? 0) + took.groups,
        );
      }
      for (final MapEntry(:key, value: micros) in inFrame.entries) {
        final place = places[key]!;
        if (micros > place.mostInAFrame) {
          places[key] = (
            whose: place.whose,
            place: place.place,
            micros: place.micros,
            mostInAFrame: micros,
            longestOnce: place.longestOnce,
            times: place.times,
            groups: place.groups,
          );
        }
      }
    }
    return places.values.toList()
      ..sort((a, b) => b.micros.compareTo(a.micros));
  }

  /// What [frames] say — one at the least —, with [asks].
  @visibleForTesting
  static EngineStagesSummary summarize(
    List<StagedFrame> frames, {
    List<StagedAsk> asks = const [],
  }) {
    var slowest = frames.first;
    var whole = 0;
    for (final frame in frames) {
      whole += _whole(frame.up);
      if (_whole(frame.up) > _whole(slowest.up)) {
        slowest = frame;
      }
    }
    return EngineStagesSummary(
      frames: frames.length,
      wholeMicros: whole,
      places: _placesOf(frames),
      slowest: slowest,
      slowestPlaces: _placesOf([slowest]),
      asks: asks,
    );
  }

  static String _ms(num micros, {int width = 7}) =>
      (micros / 1000).toStringAsFixed(2).padLeft(width);

  /// A GPU column where the GPU has no clock: none, as wide as a figure.
  static final String _noClock = '—'.padLeft(7);

  /// The workgroups a frame, in thousands — a kernel's are of 64 texels
  /// or so each, so how many it ran says how many texels it wrote.
  static String _groups(num groups) =>
      groups == 0 ? '' : '  ${(groups / 1000).toStringAsFixed(1)}k';

  /// [went] — the slowest frame's finish — part by part, as the window
  /// names its parts ([finishPartsNamed]): its turn on the engine's
  /// thread, the GPU's wait, the hearing so and the canvas's other
  /// pictures; ` —` where it said none.
  ///
  /// 🔬관제 2026-12-16 (card the-first-stroke-after-launch-holds-one-
  /// screen-61-ms-on-the-surface): a first stroke's slowest frame took 18
  /// to 43 ms past what its places say, and only the longest screen's
  /// finish — the launch's — was told part by part.
  static String _went(ScreenFinish? went) => switch (went) {
    null => ' —',
    final went => [
      for (final (name, micros) in finishPartsNamed(
        queued: went.queued,
        polled: went.polled,
        heard: went.heard,
        together: went.together,
      ))
        '  $name${_ms(micros, width: 6)}',
    ].join(),
  };

  /// What callers waited for the engine's thread within the slowest frame
  /// ([GpuPlaceWhose.ask]) — the app's frame among them, the longest once
  /// first: each its place, the longest once and its times; ` —` where
  /// none waited.
  static String _waited(List<GpuPlaceTook> took) {
    final asks = [
      for (final one in took)
        if (one.whose == GpuPlaceWhose.ask) one,
    ]..sort((a, b) => b.longest.compareTo(a.longest));
    return asks.isEmpty
        ? ' —'
        : [
            for (final ask in asks.take(waitsShown))
              '  ${shortPlace(ask.place)}${_ms(ask.longest, width: 6)} '
                  '${ask.times}x',
          ].join();
  }

  static String _placeLine(StagedPlace place, int frames, {String most = ''}) =>
      ' ${place.whose.name} ${place.place.padRight(28)}'
      '${_ms(place.micros / frames)}$most  '
      '${(place.times / frames).toStringAsFixed(1)}x'
      '${_groups(place.groups / frames)}';

  /// The readout's lines of [summary]: the frames kept — a frame's
  /// milliseconds on the average, whole, the GPU's and the engine
  /// thread's, then place by place, each with the most it took in one
  /// frame, its times a frame and its workgroups —, and the slowest frame,
  /// with what it was drawn as. `timed, no frame yet` with none.
  ///
  /// 🗣️관제 2026-11-23 23:51, of a device whose GPU has no clock
  /// ([clocked] false): 「단계 GPU 시간 칸만 「이 기기는 시각 쿼리 없음」으로
  /// 비우고, 나머지 숫자는 기다림 없이 그대로」 — its GPU columns say none
  /// rather than a zero, which reads as measured and free.
  static List<String> lines(
    EngineStagesSummary? summary, {
    required bool clocked,
  }) {
    if (summary == null) {
      return const <String>['STAGES  timed, no frame yet'];
    }
    final frames = summary.frames;
    final slowest = summary.slowest;
    int of(List<StagedPlace> places, GpuPlaceWhose whose) =>
        EngineStagesSummary.microsOf(places, whose: whose);
    String gpu(num micros) => clocked ? _ms(micros) : _noClock;
    return <String>[
      'STAGES  ${frames}f  a frame${_ms(summary.wholeMicros / frames)}  '
          'gpu${gpu(summary.gpuMicros / frames)}  '
          'cpu${_ms(summary.cpuMicros / frames)}',
      if (!clocked) ' gpu: no timestamp queries on this device',
      for (final place in summary.places.take(placesShown))
        _placeLine(
          place,
          frames,
          most:
              '  max${_ms(place.mostInAFrame, width: 7)}'
              '  once${_ms(place.longestOnce, width: 7)}',
        ),
      'SLOWEST${_ms(_whole(slowest.up))}  '
          'draw${_ms(slowest.up.draw, width: 6)}  '
          'finish${_ms(slowest.up.finish)}  '
          'show${_ms(slowest.up.show, width: 6)}'
          '${switch (slowest.asked) {
            null => '',
            final asked => '  ${screenAskWords(asked)}',
          }}',
      '        gpu${gpu(of(summary.slowestPlaces, GpuPlaceWhose.gpu))}  '
          'cpu${_ms(of(summary.slowestPlaces, GpuPlaceWhose.cpu))}',
      '        went${_went(slowest.up.went)}',
      '        waited${_waited(slowest.took)}',
      for (final place in summary.slowestPlaces.take(slowestPlacesShown))
        _placeLine(place, 1),
      'ASKS    ${summary.asks.length} places since on',
      for (final ask in summary.asks.take(asksShown))
        ' ask ${ask.place.padRight(28)}'
            '  once${_ms(ask.longest, width: 7)}  ${ask.times}x',
    ];
  }
}
