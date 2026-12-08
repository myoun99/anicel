import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_camera_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_projection_row.dart';

/// 🔬Card conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file
/// (2026-12-03, Surface, the 1500-cut test file): the conte rail asks each
/// projection row's row in hand many times a build, rebuilt at every cut a
/// run crosses, and each ask walked the track's cuts — 616 of the UI
/// thread's 12,308 sampled ms through 10 s of the conte playback.
void main() {
  const t = TrackId('t');
  final camera = LayerRowAddress(trackCameraRowId(t));

  test('🚨asked again — whichever cut is stood in — a list of cuts is walked '
      'no more', () {
    final reads = _Reads();
    final cuts = List<Cut>.unmodifiable([
      for (var i = 0; i < 600; i += 1) _CountedCut('c$i', reads),
    ]);
    reads.count = 0;

    projectionRowInHandOn(cuts, camera, standingIn: const CutId('c599'));
    final walked = reads.count;
    expect(
      walked,
      greaterThanOrEqualTo(600),
      reason: '⛔CONTROL: one walk reads every cut',
    );

    for (var i = 0; i < 600; i += 3) {
      expect(
        projectionRowInHandOn(cuts, camera, standingIn: CutId('c$i'))?.cut.id,
        CutId('c$i'),
      );
    }
    expect(reads.count, walked, reason: 'read off the one walk');
  });

  test('a list made anew is walked anew — what was found of the old one does '
      'not answer for it', () {
    final first = [_cutWithCamera('a', 'a-cam'), _cutWithCamera('b', 'b-cam')];
    expect(
      projectionRowInHandOn(first, camera, standingIn: const CutId('b'))?.row.id,
      const LayerId('b-cam'),
    );

    final again = [first.first, _cutWithCamera('b', 'b-cam-2')];

    expect(
      projectionRowInHandOn(again, camera, standingIn: const CutId('b'))?.row.id,
      const LayerId('b-cam-2'),
    );
  });

  test('a cut id held twice answers with the first of it that holds the row, '
      'as the walk meets it', () {
    final cuts = [
      _cutWithCamera('a', 'a-cam'),
      _cutWithCamera('b', null),
      _cutWithCamera('b', 'b-cam-second'),
      _cutWithCamera('b', 'b-cam-third'),
    ];

    expect(
      projectionRowInHandOn(cuts, camera, standingIn: const CutId('b'))?.row.id,
      const LayerId('b-cam-second'),
    );
  });
}

/// A cut whose camera layer is [cameraId] — none where it is null.
Cut _cutWithCamera(String id, String? cameraId) => Cut(
  id: CutId(id),
  name: id,
  duration: 12,
  canvasSize: const CanvasSize(width: 8, height: 8),
  layers: [
    if (cameraId != null)
      Layer(
        id: LayerId(cameraId),
        name: 'Camera',
        kind: LayerKind.camera,
        frames: const [],
      ),
  ],
);

final class _Reads {
  int count = 0;
}

/// A cut with a camera layer that counts each read of its layers.
class _CountedCut extends Cut {
  _CountedCut(String id, this._reads)
    : super(
        id: CutId(id),
        name: id,
        duration: 12,
        canvasSize: const CanvasSize(width: 8, height: 8),
        layers: [
          Layer(
            id: LayerId('$id-cam'),
            name: 'Camera',
            kind: LayerKind.camera,
            frames: const [],
          ),
        ],
      );

  final _Reads _reads;

  @override
  List<Layer> get layers {
    _reads.count += 1;
    return super.layers;
  }
}
