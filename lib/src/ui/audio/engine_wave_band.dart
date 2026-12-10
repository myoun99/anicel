import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/painting.dart' show Rect;
import 'package:gpu_engine/gpu_engine.dart' show GpuWaveView;

import '../../native/app_gpu_engine.dart';
import '../../native/engine_wave_peaks.dart';
import '../../services/audio/audio_peaks_extractor.dart';
import '../timeline/timeline_grid_screen.dart';
import '../timeline/timeline_grid_tile_picture.dart';

/// A sound's peaks and the views the waveform pass draws it by
/// ([engineWaveViewsOf]), in turn.
typedef EngineWaveDrawing = ({AudioPeaks peaks, List<GpuWaveView> views});

/// Sounds' bands baked on the engine into one picture and laid on the
/// grid's screen the slot painting them lays on ([TimelineGridScreenSlot]) —
/// how a band is drawn where no row's tile holds it: the viewer's face, the
/// offset strip. One picture: the screen's lay writes what it lays, it does
/// not draw it over what is there, so two bands laid over each other would
/// leave one.
///
/// Kept while what it was baked of stays the same and its flush drew it —
/// baked again where that drew nothing, as its painter paints again
/// (`_GridScreen._picturesLost`) — let go of with the engine it was baked
/// on, and by its owner ([letGo]).
final class EngineWaveBand {
  EngineWaveBand() {
    _onTheEngine.start();
  }

  late final StandsOnTheAppsEngine _onTheEngine = StandsOnTheAppsEngine(
    letGo: _drop,
  );

  TimelineGridTilePicture? _picture;
  List<Object>? _bakedOf;

  /// Lays [bands] baked into one picture onto [onto] of the painting slot,
  /// [devicePixelRatio] device pixels to a logical one — answering whether
  /// the frame up shows them ([TimelineGridScreenLaying.lay]), and null
  /// where it laid none: no screen lays there, or the engine makes no such
  /// picture. Its painter draws them itself where they are not shown
  /// ([TimelineGridScreenSlot.drawItselfWhere]).
  bool? layOn(
    Rect onto,
    List<EngineWaveDrawing> bands,
    double devicePixelRatio,
  ) {
    final laying = TimelineGridScreenSlot.laying;
    if (laying == null) {
      return null;
    }
    final width = (onto.width * devicePixelRatio).ceil();
    final height = (onto.height * devicePixelRatio).ceil();
    if (width <= 0 || height <= 0) {
      return true;
    }
    final bakedOf = <Object>[
      width,
      height,
      for (final (:peaks, :views) in bands) ...[peaks, ...views],
    ];
    var picture = _picture;
    if (picture == null ||
        picture.picture.isLost ||
        !listEquals(bakedOf, _bakedOf)) {
      final baked = _baked(width, height, bands);
      if (baked == null) {
        return null;
      }
      _drop();
      _picture = picture = baked;
      _bakedOf = bakedOf;
    }
    return laying.lay(
      (
        picture: picture,
        from: Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        onto: Rect.fromLTWH(
          onto.left,
          onto.top,
          width / devicePixelRatio,
          height / devicePixelRatio,
        ),
      ),
    );
  }

  static TimelineGridTilePicture? _baked(
    int width,
    int height,
    List<EngineWaveDrawing> bands,
  ) {
    final batch = appGpuGridKernels.kept.batch;
    final picture = batch.picture(width, height);
    if (picture == null) {
      return null;
    }
    for (final (:peaks, :views) in bands) {
      for (final view in views) {
        batch.wave(picture, EngineWavePeaks.of(peaks), view);
      }
    }
    return TimelineGridTilePicture(picture);
  }

  void _drop() {
    _picture?.letGo();
    _picture = null;
    _bakedOf = null;
  }

  /// Lets go of what it keeps, and hears the engine no more.
  void letGo() {
    _onTheEngine.stop();
    _drop();
  }
}
