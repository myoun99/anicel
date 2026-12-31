import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../../../models/block_row_swap.dart';
import '../../../models/cel_bank_lanes.dart';
import '../../../models/drawing_block_move.dart';
import '../../../models/frame.dart';
import '../../../models/frame_id.dart';
import '../../../models/import/cut_folder_parse.dart' show labelOfPickedPicture;
import '../../../models/layer.dart';
import '../../../models/layer_id.dart';
import '../../../models/layer_kind.dart';
import '../../../models/media_asset.dart';
import '../../../models/revise_letters.dart';
import '../../../models/movie_clock.dart' show ProjectClock;
import '../../../models/storyboard_coverage.dart' show ConteFrames;
import '../../../models/timeline_coverage.dart'
    show TimelineDrawingBlock, drawingBlocks;
import '../../../models/timeline_empty_gaps.dart' show emptyGapsBetween;
import '../../../models/timeline_exposure.dart';
import '../../../models/timeline_repeat.dart' show rederiveRunBehaviors;
import '../../../models/track_se_window.dart';
import '../../../services/audio/audio_peaks_extractor.dart';
import '../../../services/import/media_import_planner.dart' show placesAStill;
import '../../../services/import/placed_names.dart';
import '../../../services/media/media_facts.dart'
    show MediaFacts, placedPicturesOf;
import '../../../services/persistence/session_scratch.dart';
import '../../timeline/timeline_drag_preview.dart';

/// A FILE FROM THE POOL, HELD OVER THE TIMELINE — 「끄는 동안 보이는 것은
/// 놓았을 때 생길 것이다」 (미디어 배치 라운드 2d 2부).
///
/// 🚨★★★**ONE PUBLISHER.** Every silhouette the round asks for is this
/// object's, on the ONE preview channel every other drag already uses
/// ([TimelineDragPreview]), so a file being dragged and a block being
/// dragged are shown by the same code. ⛔A second surface that drew its own
/// idea of the drop is exactly the split the user refused (2026-09-12:
/// 「법 하나로 통일하면서 기존에있는거 잘 쓰면서」).
///
/// ⛔**IT PLANS NOTHING OF ITS OWN.** What the blocks in the way do comes
/// back from [planDrawingRangeMove] — the planner the landing itself runs
/// ([ImportLanding] 의 `_landIntoRow`), which is the planner a BLOCK drag
/// runs. That is what makes 「밀림까지 실시간」 true rather than similar
/// (Q1, 2026-09-12).
///
/// ⚠️It mints NO ids. The cells a drop would author do not exist, so the
/// preview carries placeholder [FrameId]s that never reach the repository —
/// the commit reads its own plan, never this channel (`EditorDragSession`
/// states that law for every drag). Minting here would burn an id per
/// pointer step on a drag that may never land.
class MediaPlacementDrag {
  MediaPlacementDrag({
    required ValueNotifier<TimelineDragPreview?> preview,
    required Layer? Function(LayerId layerId) layerById,
    required int Function() cutFrameCount,
    required ConteFrames? Function() conteFrames,
    required int Function() drawnFrameCount,
    required MediaAsset? Function(String path) assetFor,
    required AudioPeaks? Function(String path) peaksFor,
    required ProjectClock Function() clock,
    required MediaFacts? Function(String path) factsOf,
    required Layer? Function(LayerId layerId) seRowFor,
    required TrackSeWindow Function() seWindow,
    required ReviseLetters Function() letters,
  }) : _preview = preview,
       _layerById = layerById,
       _cutFrameCount = cutFrameCount,
       _conteFrames = conteFrames,
       _drawnFrameCount = drawnFrameCount,
       _assetFor = assetFor,
       _peaksFor = peaksFor,
       _clock = clock,
       _factsOf = factsOf,
       _seRowFor = seRowFor,
       _seWindow = seWindow,
       _letters = letters;

  final ValueNotifier<TimelineDragPreview?> _preview;
  final Layer? Function(LayerId layerId) _layerById;
  /// Where a row that tiles its cut stops (the conte 尺), and where
  /// hold/repeat ghosts fill to (the DRAWN end, F-227) — two questions.
  final int Function() _cutFrameCount;
  final ConteFrames? Function() _conteFrames;
  final int Function() _drawnFrameCount;

  /// The pool entry for a path — the PROJECT's own lookup
  /// ([Project.mediaAssetByPath]). ⛔Not a scan of its own: 「이 경로의 풀
  /// 항목」은 이미 답이 있는 질문이고, 두 번째 구현은 사본이다.
  final MediaAsset? Function(String path) _assetFor;
  final AudioPeaks? Function(String path) _peaksFor;
  final ProjectClock Function() _clock;

  /// What the pool has read of a picture file — a movie's rate, which its
  /// frames are counted in the project's by ([placedPicturesOf]).
  final MediaFacts? Function(String path) _factsOf;

  /// The SE row by id, in its TRACK-global form, and the converter between
  /// the cut's frames and the track's — the two doors `landSound` uses.
  /// ⛔[_layerById] is not one of them: it walks the open cut, and an SE row
  /// is not in it.
  final Layer? Function(LayerId layerId) _seRowFor;
  final TrackSeWindow Function() _seWindow;

  /// The letters the work reads a correction in a file's name by.
  final ReviseLetters Function() _letters;

  /// The files at [paths] stand over [layerId]'s frame area at [frameIndex]:
  /// draw what letting go there would make — the files one after another,
  /// as they land (🗣️F-702-Q3 「고른 것 전부를 풀의 순서대로 이어 놓기」).
  ///
  /// ⚠️Whether they may land there at all is NOT asked here — the entrance
  /// already asked it (`dropSpotFor`), and a second answer is a second rule.
  /// This draws what the caller says is a landing.
  void showOnFrames({
    required LayerId layerId,
    required int frameIndex,
    required List<String> paths,
  }) {
    final row = _layerById(layerId);
    if (row == null) {
      return clear();
    }
    var count = 0;
    for (final path in paths) {
      final cells = _cellsFor(path);
      if (cells == null || cells < 1) {
        // Nothing yet says how long this file is (a sound whose conform has
        // not answered). Nothing is drawn rather than a length invented.
        return clear();
      }
      count += cells;
    }
    if (count < 1) {
      return clear();
    }
    final after = planDrawingRangeMove(
      source: _placedCells(frameIndex, count),
      target: row,
      rangeStartIndex: frameIndex,
      rangeEndIndexExclusive: frameIndex + count,
      // The cells are BUILT where they would land, so the plan moves them
      // nowhere — the same shape `_landIntoRow` hands it after the window.
      frameDelta: 0,
      // Built cells are in no bank yet, so no other lane can show them.
      sourceBank: CelBankLanes.unshared,
      // A medium put on a row is an insertion, not a move (F-384-Q1).
      landing: const LandingPushesThem(),
      conte: _conteFrames(),
    )?.targetAfter;
    if (after == null) {
      return clear();
    }
    _preview.value = MediaPlacementPreview(
      previewLayers: {
        layerId: rederiveRunBehaviors(
          after,
          drawnFrameCount: _drawnFrameCount(),
        ),
      },
      silhouette: (
        layerId: layerId,
        startIndex: frameIndex,
        endIndexExclusive: frameIndex + count,
      ),
    );
  }

  /// The file stands over a REFERENCE row it would swap into (I-47): what
  /// would change is the row's own block — nothing moves and nothing new is
  /// made — so that block is the silhouette (Q1 2026-09-27: 「끄는 동안 행
  /// 위에 바뀔 블록이 실루엣으로 보이고」), and no preview row: the row stays
  /// as it is, like an SE cell's.
  ///
  /// ⚠️One span, from the row's first block to its last: a reference row is
  /// one block by construction (a still's pinned cel, a movie's one block),
  /// and the preview holds one silhouette.
  void showOnReference({required LayerId layerId}) {
    final row = _layerById(layerId);
    final blocks = row == null
        ? const <TimelineDrawingBlock>[]
        : drawingBlocks(row.timeline);
    if (blocks.isEmpty) {
      return clear();
    }
    _preview.value = MediaPlacementPreview(
      silhouette: (
        layerId: layerId,
        startIndex: blocks.first.startIndex,
        endIndexExclusive: blocks.last.endIndexExclusive,
      ),
    );
  }

  /// SOUNDS over an SE row's empty cell: the blocks they would lay from
  /// there one after another (🗣️F-702-Q3), each as long as its sound and no
  /// longer than its gap (「다음 블록까지」) — up to the first that would not
  /// land, as each lands where the last ended.
  ///
  /// ⛔Only the SPAN, and no preview row. A sound lands through
  /// `planSeTakePlacement` — the one planner for putting a sound on a row —
  /// and a preview that wrote the block itself would be the second way in
  /// that the landing's own comment forbids. Nothing moves for a sound, so
  /// there is nothing else to show.
  /// 🚨An SE row lives on the TRACK, not in the cut: [_layerById] answers
  /// null for one, which is why the first draft of this drew nothing at all
  /// (the mutant that removed its body survived — the hole and the bug were
  /// the same hole). The row comes from the track door and the cell is
  /// converted onto the track's axis, exactly as `landSound` does it.
  void showOnSeCell({
    required LayerId layerId,
    required int frameIndex,
    required List<String> paths,
  }) {
    final row = _seRowFor(layerId);
    if (row == null) {
      return clear();
    }
    final start = _seWindow().toGlobalFrame(frameIndex);
    var end = start;
    for (final path in paths) {
      final peaks = _peaksFor(path);
      if (peaks == null) {
        // No conform yet: nothing is drawn rather than a length invented
        // (the conform answers asynchronously and the hover cannot wait for
        // it).
        break;
      }
      final gaps = emptyGapsBetween(
        row,
        end,
        end + _soundFramesFor(path, peaks),
      );
      // ⛔The landing's own two rules, not a second reading of them: the
      // gap must begin AT the cell, and the block is as long as the gap
      // answers (「다음 블록까지」). `landSound` refuses and clips by exactly
      // these.
      if (gaps.isEmpty || gaps.first.startIndex != end) {
        break;
      }
      end += gaps.first.length;
    }
    if (end == start) {
      return clear();
    }
    _preview.value = MediaPlacementPreview(
      // Back on the CUT's axis by construction: the drop's own cell, plus a
      // length the track's axis measured. The row that paints this is the
      // cut-local display clone, and a global index would land elsewhere.
      silhouette: (
        layerId: layerId,
        startIndex: frameIndex,
        endIndexExclusive: frameIndex + end - start,
      ),
    );
  }

  /// The files at [paths] stand in the gap [slot] of the LAYER AREA: draw
  /// the ROWS they would make there (유저 2026-09-12, Q2: 「목업대로 — 실루엣
  /// 행을 끼운다」), a row a file, the first on top (🗣️F-702-Q9 「새 레이어는
  /// 풀 순서대로 여럿」).
  ///
  /// What KIND of row, and how long its block, is the landing's own branch
  /// asked at hover time ([placesAStill]): one picture of a kind that holds
  /// one cel becomes an image row holding the cut (`planStillImageLayer`),
  /// and the rest become cels (`planSequenceLayer`) — the kind the file's
  /// preset places it as. The count is the pool's, the count the bake writes
  /// — so the row drawn here is the row that appears.
  ///
  /// ⚠️Whether a row may go in that gap is NOT asked here: the rail's caret
  /// already asked it (`newRowInsertionForSlot`), and the caller only draws
  /// where that said yes.
  void showOnLayerSlot({required int slot, required List<String> paths}) {
    if (paths.isEmpty) {
      return clear();
    }
    _preview.value = MediaPlacementPreview(
      silhouetteSlot: slot,
      silhouetteRows: [
        for (final (index, path) in paths.indexed) _slotRowOf(path, index),
      ],
    );
  }

  /// The row the file at [path] would make in a gap of the layer area, the
  /// [index]th of the drop's — each with an id of its own, as rows are; the
  /// first the one a drop of one file makes.
  Layer _slotRowOf(String path, int index) {
    final id = index == 0
        ? _previewRowId
        : LayerId('${_previewRowId.value}-$index');
    final count = _cellsFor(path) ?? 1;
    final kind = (_assetFor(path)?.preset ?? const MediaPreset()).pictureKind;
    final cut = _cutFrameCount();
    // The name the landing gives the row ([placedNamesOf]), in the label
    // the import window starts it with.
    final asset = _assetFor(path);
    final name = placedNamesOf(
      path,
      name: mediaAssetNameFor(asset, path),
      pictures: asset?.pictures,
      mark: labelOfPickedPicture(
        mediaFileName(path),
        folders: SessionScratch.personsFoldersOf(path),
        letters: _letters(),
      ),
      letters: _letters(),
    ).row;
    return placesAStill(count, kind, ontoFrames: false)
        ? Layer(
            id: id,
            name: name,
            kind: LayerKind.image,
            frames: [
              Frame(
                id: const FrameId('placement-preview-0'),
                duration: cut,
              ),
            ],
            timeline: SplayTreeMap<int, TimelineExposure>.of({
              0: TimelineExposure.drawing(
                const FrameId('placement-preview-0'),
                length: cut < 1 ? 1 : cut,
              ),
            }),
          )
        : _placedCells(0, count).copyWith(id: id, name: name);
  }

  /// The file left, or was let go: this drag's preview goes — and only
  /// this one, never a block drag's.
  void clear() {
    if (_preview.value is MediaPlacementPreview) {
      _preview.value = null;
    }
  }

  /// How many cells [path] would become: as many of what a placement of
  /// the whole file places ([placedPicturesOf] — a movie in project frames,
  /// a PDF's pages) as its preset places ([MediaPreset.spanOf]), the span
  /// the import window starts its row from. So the row drawn here is the
  /// row that appears. A file with no count yet is one cell.
  int? _cellsFor(String path) {
    final asset = _assetFor(path);
    final frames = asset == null
        ? null
        : placedPicturesOf(asset, _factsOf(path), _clock());
    return asset == null || frames == null || frames < 1
        ? 1
        : asset.preset.spanOf(frames).count;
  }

  /// How many frames the sound at [path] would place, its conform [peaks]
  /// in hand — as many of them as its preset places ([MediaPreset.spanOf]).
  int _soundFramesFor(String path, AudioPeaks peaks) {
    final frames = peaks.durationFrames(_clock().rate);
    final preset = _assetFor(path)?.preset ?? const MediaPreset();
    return frames < 1 ? 0 : preset.spanOf(frames).count;
  }

  /// [count] cells standing at [frameIndex] — a row that exists only to be
  /// planned with.
  ///
  /// 🚨★★★**ITS ID MUST NOT BE THE TARGET'S.** [planDrawingRangeMove] reads
  /// `source.id == target.id` as a SAME-ROW slide and answers null for a
  /// delta of zero — so a synthetic row wearing the target's id silently
  /// produced no preview at all (measured: every silhouette assertion came
  /// back null). A DIFFERENT id is not a trick to get past that: it is the
  /// shape the landing itself passes (`_landIntoRow` plans a freshly minted
  /// row ONTO the real one), and the cross-row path is the one that pushes
  /// what is in the way — which is the whole of 「밀림까지 실시간」.
  ///
  /// ⚠️The ids are placeholders and never reach the repository: the commit
  /// reads its own plan, never this channel.
  static const LayerId _previewRowId = LayerId('placement-preview');

  Layer _placedCells(int frameIndex, int count) => Layer(
    id: _previewRowId,
    name: '',
    frames: [
      for (var i = 0; i < count; i += 1)
        Frame(
          id: FrameId('placement-preview-$i'),
          duration: 1,
        ),
    ],
    timeline: SplayTreeMap<int, TimelineExposure>.of({
      for (var i = 0; i < count; i += 1)
        frameIndex + i: TimelineExposure.drawing(
          FrameId('placement-preview-$i'),
          length: 1,
        ),
    }),
  );
}
