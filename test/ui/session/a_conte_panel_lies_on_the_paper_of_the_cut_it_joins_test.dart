import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_resize_anchor.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart' show LayerStackQueries;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show conteRowGlobalFrameOf;

import '../../helpers/a_session_of_painted_rows.dart';

/// A panel of the conte dragged into a cut of another paper lies on that
/// cut's, its synced rows' pictures too: a cel at another size than its cut
/// shows as an empty one (2026-12-31, the reading of card
/// inner-layers-are-proven-from-every-side). ↩️The canvas laid them, as it
/// came to that cut from one of another size.
final _farOut = TileCoord(x: 8, y: 5);

typedef _Shown = ({CanvasSize paper, List<TileCoord> tiles, int red});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Cut cutOf(EditorSessionManager s, CutId id) => s.repository
      .requireProject()
      .tracks
      .expand((track) => track.cuts)
      .firstWhere((cut) => cut.id == id);

  /// What every cel of the cut [id] shows, row by row.
  Map<LayerId, List<_Shown?>> shownIn(EditorSessionManager s, CutId id) {
    final cut = cutOf(s, id);
    return {
      for (final row in cut.layers)
        row.id: [
          for (final cel in row.frames)
            switch (s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
              s.brushFrameKeyForCut(cut, row.id, PictureId.first(cel.id)),
              read: CelRead.look,
            )) {
              final shown? => (
                paper: shown.canvasSize,
                tiles: [...shown.tiles.keys]..sort((a, b) => a.x - b.x),
                red: shown.tiles.values.first.readPixels((_, v) => v[0]),
              ),
              null => null,
            },
        ],
    };
  }

  /// Two cuts, each with a conte of three panels and a row synced on it, the
  /// first's drawn on far out too — and the second's paper is [paper].
  ({EditorSessionManager s, CutId first, CutId second}) twoPapers(
    CanvasSize paper,
  ) {
    late CutId first;
    final s = sessionOf((s) {
      mirrorsOn(s, conteRow(s, [2, 4]), 1);
      first = s.requireActiveCut.id;
    });
    final canvas = s.pixelEditing.coordinator!;
    for (final row in s.layers) {
      for (final cel in row.frames) {
        final key = s.brushFrameKeyForCut(
          s.requireActiveCut,
          row.id,
          PictureId.first(cel.id),
        );
        final drawn = canvas.currentSurfaceOf(key);
        if (drawn.tiles.values.firstOrNull case final tile?) {
          canvas.restoreSurfaceSnapshot(
            key,
            drawn.copyWith(tiles: {...drawn.tiles, _farOut: tile}),
          );
        }
      }
    }
    s.cutVerbs.duplicateActiveCut();
    final second = s.requireActiveCut.id;
    s.cutVerbs.resizeActiveCutCanvas(
      paper,
      anchor: CanvasResizeAnchor.topLeft,
    );
    return (s: s, first: first, second: second);
  }

  /// The first panel of the cut [from], dragged [frames] along the track.
  void carry(EditorSessionManager s, CutId from, int frames) {
    final track = s.activeTrack.id;
    final held = LayerRowAddress(trackConteRowId(track, seat: 0));
    final entry = s.projectSettings
        .axisForTrack(track)
        .entries
        .firstWhere((entry) => entry.cut.id == from);
    final start = conteRowGlobalFrameOf(entry, 0);
    s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: track,
      anchorRow: held,
      rows: [held],
      startFrame: start,
      endFrameExclusive: start + 2,
    );
    expect(
      s.rangeMove.beginTrackRangeMoveDrag(held.layerId),
      isTrue,
      reason: '⛔전제: the band takes the press',
    );
    s.rangeMove.updateFrameRangeMoveDrag(
      frameDelta: frames,
      targetLayerId: held.layerId,
    );
    s.rangeMove.endFrameRangeMoveDrag();
  }

  for (final (size, paper) in const [
    ('larger', CanvasSize(width: 4096, height: 2400)),
    ('much smaller', CanvasSize(width: 64, height: 64)),
  ]) {
    for (final (hot, standing) in [
      (true, 'it'),
      (true, 'the cut it leaves'),
      (false, 'it'),
    ]) {
      test('🎯a panel dragged into a cut of a $size paper lies on it, its '
          'synced row\'s picture too — and home again on its own — stood in '
          '$standing${hot ? '' : ', its pictures let go of memory'}', () async {
        final (:s, :first, :second) = twoPapers(paper);
        final [conte, synced] = cutOf(s, first).layers
            .where((row) => row.frames.isNotEmpty)
            .toList();
        final [conte2, synced2] = cutOf(s, second).layers
            .where((row) => row.frames.isNotEmpty)
            .toList();
        final was = (shownIn(s, first), shownIn(s, second));
        final wasOf = [was.$1[conte.id]!.first!, was.$1[synced.id]!.first!];
        expect(wasOf.map((shown) => shown.tiles.length), [2, 2]);
        if (!hot) {
          await letGoOfMemory(s);
        }

        s.selectCut(standing == 'it' ? second : first);
        final project = jsonEncode(s.repository.requireProject().toJson());
        carry(s, first, cutOf(s, first).duration + 1);
        expect(
          cutOf(s, second).layers.byId(conte2.id)!.frames,
          hasLength(4),
          reason: '⛔전제: it joined the other cut',
        );
        final now = shownIn(s, second);
        expect(
          [
            for (final row in [conte2, synced2])
              now[row.id]!.map((shown) => shown?.paper),
          ],
          everyElement(everyElement(paper)),
        );
        final came = [now[conte2.id]!, now[synced2.id]!];
        for (final (at, shown) in came.indexed) {
          final landed = shown.last!;
          expect(landed.red, wasOf[at].red);
          expect(
            landed.tiles,
            size == 'larger' ? wasOf[at].tiles : [TileCoord(x: 0, y: 0)],
          );
        }

        if (!hot) {
          await letGoOfMemory(s);
        }
        while (cutOf(s, first).layers.byId(conte.id)!.frames.length < 3) {
          s.undo();
        }
        expect(jsonEncode(s.repository.requireProject().toJson()), project);
        final (firstNow, secondNow) = (shownIn(s, first), shownIn(s, second));
        for (final row in [conte, synced]) {
          expect(
            firstNow[row.id]!.map((shown) => '$shown'),
            was.$1[row.id]!.map((shown) => '$shown'),
          );
        }
        for (final row in [conte2, synced2]) {
          expect(
            secondNow[row.id]!.map((shown) => '$shown'),
            was.$2[row.id]!.map((shown) => '$shown'),
          );
        }
      });
    }
  }
}
