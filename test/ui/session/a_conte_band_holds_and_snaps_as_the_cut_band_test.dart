import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/models/pixel_verb_subject.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show conteRowGlobalFrameOf;

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart';

/// 🗣️conte-band-pixel-verbs-and-attach-snap (유저 2026-12-04, 메인 PC 실기):
/// ①「콘티패널 콘티레이어, 여러행+블록 선택하고 변형도구로 일괄변형
/// 안되는거같은데 맞나? 또 통일안된부분인가」 ②「콘티패널에서 기준이 아닌
/// 다른 행(싱크나 프리나?) 선택범위로 선택할때, 블록대로 선택되는게 아니라
/// 빈공간 선택하는것처럼 자유롭게 선택되버리는데 … 근본적 해결」 ③「픽셀
/// 지우기같은게 첫프레임만 작동함」.
///
/// The conte panel's band is the track's (I-73-cross-cut-sweep), and it has
/// to answer as the timeline's band over the same rows does (CLAUDE.md
/// 절대명령 2): the cels the pixel verbs act on, and the blocks a sweep
/// snaps to — on the conte, a synced row riding it and a free one.
typedef _Group = ({
  EditorSessionManager s,
  LayerId conte,
  LayerId synced,
  LayerId free,
});

/// The cut's conte with cels on 0, 2 and 4; a synced row above it (seat 1),
/// and a free row below it (seat −1) with cels on 0 (three frames long) and
/// 3 — every cel painted.
_Group _group() {
  late LayerId conte;
  late LayerId synced;
  late LayerId free;
  final s = sessionOf((s) {
    conte = conteRow(s, [2, 4]);
    synced = mirrorsOn(s, conte, 1).single;
    s.selectLayer(conte);
    s.folders.addAttachedLayer(
      AttachedPlacement.below,
      mode: AttachedMode.free,
    );
    free = s.activeLayer!.id;
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame();
    s.exposureVerbs
      ..increaseSelectedExposure()
      ..increaseSelectedExposure();
    s.selectFrameIndex(3);
    s.createDrawingAtCurrentFrame();
    s.selectFrameIndex(0);
  });
  return (s: s, conte: conte, synced: synced, free: free);
}

/// The track's conte row at [seat].
LayerRowAddress _seat(EditorSessionManager s, int seat) =>
    LayerRowAddress(trackConteRowId(s.activeTrack.id, seat: seat));

/// Frame [own] of the active cut's conte rows on the track's axis.
int _onTrack(EditorSessionManager s, int own) => conteRowGlobalFrameOf(
  s.projectSettings
      .axisForTrack(s.activeTrack.id)
      .entries
      .firstWhere((entry) => entry.cut.id == s.requireActiveCut.id),
  own,
);

/// What the pixel verbs read off the band — the cels each acts on.
({
  Set<BrushFrameKey> cels,
  Set<BrushFrameKey> transformed,
  PixelVerbSubject subject,
})
_ladder(EditorSessionManager s) => (
  cels: s.pixelVerbs.pixelVerbCellKeys().toSet(),
  transformed: s.pixelVerbs.transformCellKeys().toSet(),
  subject: s.pixelVerbs.pixelVerbSubject,
);

/// The alpha of the first pixel of the cel [key] names, 0 for an empty one.
int _alphaOf(EditorSessionManager s, BrushFrameKey key) {
  final tile = s.pixelEditing.coordinator!
      .currentSurfaceOf(key)
      .tileAt(TileCoord(x: 0, y: 0));
  return tile == null ? 0 : tile.readPixels((_, view) => view[3]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('🎯①③ the pixel verbs over the conte panel\'s band act on the cels '
      'the timeline\'s band over the same rows names — the conte, its synced '
      'row and its free row, every frame of it', () {
    final of = _group();
    final s = of.s;
    s.selectLayer(of.conte);
    sweep(s, of.synced, from: 0, to: 3, over: of.free);
    final band = s.frameRangeSelection.value!;
    expect(band.spanLayerIds, hasLength(3), reason: '⛔전제: three rows');
    final timeline = _ladder(s);
    expect(
      timeline.cels.length,
      greaterThan(3),
      reason: 'LIVENESS: every frame of every row, not the cel stood on',
    );
    expect(
      timeline.subject,
      PixelVerbSubject.range,
      reason: 'LIVENESS: the band is what the verbs say they act on',
    );

    s.frameRangeSelection.value = null;
    s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: s.activeTrack.id,
      anchorRow: _seat(s, 1),
      rows: [_seat(s, 1), _seat(s, 0), _seat(s, -1)],
      startFrame: _onTrack(s, band.startIndex),
      endFrameExclusive: _onTrack(s, band.endIndexExclusive),
    );

    final conte = _ladder(s);
    expect(conte.cels, timeline.cels);
    expect(conte.transformed, timeline.transformed);
    expect(conte.subject, timeline.subject);
  });

  test('🎯③ a pixel verb over a band across two cuts\' conte empties every '
      'cel of it, in each cut', () {
    late LayerId first;
    late LayerId second;
    final s = sessionOf((s) {
      first = conteRow(s, [2]);
      s.cutVerbs.createCut();
      second = conteRow(s, [2]);
    });
    final cuts = s.repository.requireProject().tracks.single.cuts;
    final firstCut = cuts.firstWhere((cut) => cut.layers.byId(first) != null);
    final keys = [
      for (final cel in firstCut.layers.byId(first)!.frames)
        s.brushFrameKeyForCut(firstCut, first, PictureId.first(cel.id)),
      for (final cel in s.layers.firstWhere((row) => row.id == second).frames)
        s.brushFrameKeyForCut(
          s.requireActiveCut,
          second,
          PictureId.first(cel.id),
        ),
    ];
    for (final key in keys.where((key) => key.cutId == firstCut.id)) {
      s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
        key,
        aCelFilled(firstCut.canvasSize, const [200, 0, 0, 255]),
      );
    }
    expect(
      [for (final key in keys) _alphaOf(s, key)],
      everyElement(255),
      reason: '⛔전제: every cel painted',
    );
    final entries = s.projectSettings.axisForTrack(s.activeTrack.id).entries;
    s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: s.activeTrack.id,
      anchorRow: _seat(s, 0),
      startFrame: entries.first.startFrame,
      endFrameExclusive: entries.last.endFrame,
    );

    // Copied, the line is one row of pictures, whichever cut each is in.
    s.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
    expect(
      [for (final row in s.appClipboard.pixels.clip!.rows) row.length],
      [keys.length],
    );

    s.pixelVerbs.pixelVerbStep(CelPixelVerb.clearPixels).step();

    expect([for (final key in keys) _alphaOf(s, key)], everyElement(0));
  });

  for (final (name, rowOf, seat) in <(String, LayerId Function(_Group), int)>[
    ('the conte', (of) => of.conte, 0),
    ('its synced row', (of) => of.synced, 1),
    ('its free row', (of) => of.free, -1),
  ]) {
    test('🎯② a sweep over $name on the conte panel snaps to the blocks the '
        'timeline\'s sweep over it snaps to', () {
      final of = _group();
      final s = of.s;
      sweep(s, rowOf(of), from: 1, to: 1);
      final band = s.frameRangeSelection.value!;
      expect(
        band.endIndexExclusive - band.startIndex,
        greaterThan(1),
        reason: '⛔전제: the timeline\'s sweep took a block',
      );

      s.frameRangeSelection.value = null;
      s.rangeSelections.updateTrackRangeSelection(
        trackId: s.activeTrack.id,
        anchorRow: _seat(s, seat),
        anchorGlobalFrame: _onTrack(s, 1),
        headGlobalFrame: _onTrack(s, 1),
      );

      final onTrack = s.trackFrameRangeSelection.value!;
      expect(
        (onTrack.startFrame, onTrack.endFrameExclusive),
        (_onTrack(s, band.startIndex), _onTrack(s, band.endIndexExclusive)),
      );
    });
  }
}
