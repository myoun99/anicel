import 'package:flutter/foundation.dart';

import '../../services/brush_frame_store.dart';
import '../../services/brush_tip_stamp_cache.dart';
import '../../services/history_manager.dart';
import '../../services/memory_allowance.dart';
import '../canvas/tile_picture_budget.dart';
import '../media/viewer_raster_budget.dart';
import '../playback/playback_cache_budget.dart';
import 'movie_allowance.dart';

/// One line of the memory tab's allowance: a holder the session can set a
/// ceiling on — its law for the device, the floor it keeps under a memory
/// warning, and the census rows it accounts for.
///
/// 🗣️유저 2026-09-16: 「타일그림이나 렌더링이나 그런 관련된거 바뀔수있으니
/// 낡지않을구조로」 — a holder is ONE entry here. Adding one is this list plus
/// the line that applies it (`_applyCacheBudgets`); the tab's 「inside the
/// allowance / outside it」 reads [censusIds], so a cache that gains a
/// ceiling moves inside without a word of UI changing. Before this the
/// budgets were nine hand-written fields, and a new holder was six edits.
///
/// ⛔EVERY holder the session can set a ceiling on is an entry. Scaling only
/// the device-scaled ones would make the allowance a lie: the native
/// uploads' 640MB would sit outside it, one of the largest (and playback's
/// 600MB did, until it took the cels' law). 🗣️유저 2026-09-16 (memory-allowance-Q2): 「천장을 걸 수 있는
/// 것은 전부 허용치 안으로」 — so the framework's image cache (ceilinged
/// by the binding at startup) is an entry too; ↩️the engine's parked tile
/// blocks were one with it (a compile-time cap in C until then) till no
/// block parked any more (2026-11-21, `TileBlocks`). What is sized by
/// the screen and has no cache to cap is not — and says so by being a
/// census row no entry names.
enum CacheBudgetLine {
  /// The drawings' hot tier.
  drawings({'drawings'}),

  /// The sheet-ink stores TOGETHER, split evenly between them.
  ///
  /// ⛔One share, not one per store: the census already shows them as ONE
  /// holding, and each running on a law of its own would multiply the
  /// handwriting's memory by the number of sheets.
  ///
  /// 🗣️A viewer's share (유저 sheet-ink-takes-a-cels-share-Q1, 2026-10-30:
  /// 「뷰어 크기로 줄인다」) — ↩️the cels' own law until then: handwriting
  /// took as much of the allowance as the drawings (about 1.1GB of 5585MB),
  /// a share the drawings and the frames' pictures could not use while it
  /// stood empty.
  sheetInk({'sheetInk'}),

  undo({'undo'}),

  /// The frames' pictures every screen shows — the pictures claiming it
  /// first (`PlaybackCacheBudgetEnforcer`).
  playback({'framePictures'}),

  /// ONE viewer's pages; each mounted viewer keeps its own.
  viewerPages({'viewerPages'}),

  storyboardThumbnails({'storyboardThumbnails'}),

  /// The sheets' media images — logos, covers, the photos on their ink.
  sheetImages({'sheetImages'}),

  /// ↩️`nativeUploads` stood before this one till 2026-11-12: the C
  /// engine's copies of stamps and of mask alphas, which went with the
  /// last kernel that read them (C ABI 80).
  ///
  /// ↩️`liveStroke` stood after this one till 2026-11-14: 96MB of the
  /// allowance for the live stroke's resident Dart results
  /// (`BrushLiveStrokeRasterizer.residentResultByteBudget`), which the app
  /// had not held since its strokes went to the engine — and no census row
  /// counted. They went with the last route that kept them (board
  /// `the-off-engine-cpu-commit-lives-only-for-tests`); the engine's
  /// strokes are its pool's.
  brushTips({'brushTips'}),

  /// The framework's own image cache — `Image.asset` and its kind. This app
  /// decodes its own pixels, so the ceiling suits a cache that is nearly
  /// empty; it exists so a list of assets added one day cannot quietly take
  /// the framework's default tenth of a gigabyte.
  ///
  /// ↩️`enginePool` stood after this one till 2026-11-21: 512MB of the
  /// allowance for the engine's tile blocks parked for reuse, which went
  /// with the lists (유저 on card cel-originals-are-held-twice-in-ram-
  /// and-on-the-gpu, Q7: 「타일풀은 아예 없애는걸로 가자」).
  imageCache({'imageCache'}),

  /// The canvas's tile pictures — every decoded tile's GPU copy, truths and
  /// stand-ins. Ceilinged since 2026-09-16 (render round): the ones no
  /// canvas is showing go, the ones on screen never do
  /// ([TilePictureBudget]).
  tileImages({'tileImages'}),

  /// The movies open for reading — each the decoder's own buffers
  /// ([movieOpenBytesOf]), which the session's movie reader keeps within
  /// this line: the cut looked at opens the movies that fit, and the rest
  /// stand blank, warned, till they are rasterized (유저 12-10,
  /// a-session-opens-at-most-eight-movies-Q2 = 1). The census counts them
  /// as this line does (`movieDecoders`).
  movies({'movieDecoders'});

  const CacheBudgetLine(this.censusIds);

  /// The memory census rows this line is the ceiling of.
  final Set<String> censusIds;

  /// Whether some line accounts for the census row [id] — the tab draws
  /// that row inside the allowance, and names the rest as outside it.
  static bool covers(String id) =>
      values.any((line) => line.censusIds.contains(id));

  /// The framework's image cache ceiling ([imageCache]).
  static const int frameworkImageCacheBytes = 8 * 1024 * 1024;

  /// This line's budget on a device with [physicalMemoryBytes] of RAM — null
  /// (no engine: tests, host runs) keeps the desktop-class ceiling, as every
  /// device law here already does.
  int lawFor({required int? physicalMemoryBytes}) => switch (this) {
    // 🗣️The frames' pictures take the cels' own law (유저 F-504-Q1,
    // 2026-10-30: 「그리는셀 시트잉크가 각 1.5gb인데 재생이 600mb? … 너무
    // 심하게 낮지않나?」) — ↩️a fixed 600MB until then.
    CacheBudgetLine.drawings ||
    CacheBudgetLine.playback => deviceScaledHotCelBudget(
      physicalMemoryBytes: physicalMemoryBytes,
    ),
    CacheBudgetLine.undo => deviceScaledUndoByteBudget(
      physicalMemoryBytes: physicalMemoryBytes,
    ),
    CacheBudgetLine.sheetInk ||
    CacheBudgetLine.viewerPages ||
    CacheBudgetLine.storyboardThumbnails ||
    CacheBudgetLine.sheetImages => viewerRasterBytesFor(
      physicalMemoryBytes: physicalMemoryBytes,
    ),
    CacheBudgetLine.brushTips => BrushTipStampCache.defaultByteBudget,
    CacheBudgetLine.imageCache => frameworkImageCacheBytes,
    CacheBudgetLine.tileImages => TilePictureBudget.deviceScaledByteBudget(
      physicalMemoryBytes: physicalMemoryBytes,
    ),
    CacheBudgetLine.movies => movieOpenBytesFor(
      physicalMemoryBytes: physicalMemoryBytes,
    ),
  };

  /// The least this line may be scaled to: what it already keeps under a
  /// memory warning — or nothing, for a cache that always keeps its newest
  /// entry whatever its budget says.
  int get floor => switch (this) {
    CacheBudgetLine.drawings => BrushFrameStore.hotCelFloorBytes,
    CacheBudgetLine.undo => HistoryManager.retainedByteBudgetUnderPressure,
    CacheBudgetLine.playback => playbackCacheBudgetUnderPressureBytes,
    CacheBudgetLine.viewerPages ||
    CacheBudgetLine.storyboardThumbnails ||
    CacheBudgetLine.sheetImages => viewerPageBytesAtCap,
    CacheBudgetLine.sheetInk ||
    CacheBudgetLine.brushTips ||
    CacheBudgetLine.imageCache ||
    CacheBudgetLine.tileImages => 0,
    // One movie of the size measured, however small the allowance.
    CacheBudgetLine.movies => movieOpenBytes,
  };
}

/// Every cache's budget, as ONE set — the numbers the memory tab's
/// allowance moves together, one per [CacheBudgetLine].
///
/// 🗣️유저 2026-09-11: 「앱이 사용하기로 허가된 메모리? 유저가 커스텀하는?
/// … RAM/8얘기는 그걸 바탕으로 정해진다던가?」 Each cache keeps its own law
/// for the device (cels RAM/4, undo RAM/8, a viewer a sixth of the cels);
/// the allowance SCALES them, every one by the same factor.
@immutable
class CacheBudgets {
  const CacheBudgets._(this._bytes);

  /// [lines] made explicit, byte for byte — a test's fixture, or the
  /// [floors]. Every line must be given.
  factory CacheBudgets.of(Map<CacheBudgetLine, int> lines) {
    assert(
      lines.length == CacheBudgetLine.values.length,
      'every line needs a budget: ${CacheBudgetLine.values.toSet().difference(lines.keys.toSet())}',
    );
    return CacheBudgets._(Map.unmodifiable(lines));
  }

  /// Today's budgets on a device with [physicalMemoryBytes] of RAM.
  factory CacheBudgets.forDevice({required int? physicalMemoryBytes}) =>
      CacheBudgets._(
        Map.unmodifiable({
          for (final line in CacheBudgetLine.values)
            line: line.lawFor(physicalMemoryBytes: physicalMemoryBytes),
        }),
      );

  /// The least each line may be scaled to.
  static final CacheBudgets floors = CacheBudgets._(
    Map.unmodifiable({
      for (final line in CacheBudgetLine.values) line: line.floor,
    }),
  );

  final Map<CacheBudgetLine, int> _bytes;

  int operator [](CacheBudgetLine line) => _bytes[line]!;

  int get drawings => this[CacheBudgetLine.drawings];
  int get sheetInk => this[CacheBudgetLine.sheetInk];
  int get undo => this[CacheBudgetLine.undo];
  int get playback => this[CacheBudgetLine.playback];
  int get viewerPages => this[CacheBudgetLine.viewerPages];
  int get storyboardThumbnails => this[CacheBudgetLine.storyboardThumbnails];
  int get sheetImages => this[CacheBudgetLine.sheetImages];
  int get brushTips => this[CacheBudgetLine.brushTips];
  int get imageCache => this[CacheBudgetLine.imageCache];
  int get tileImages => this[CacheBudgetLine.tileImages];
  int get movies => this[CacheBudgetLine.movies];

  int get total => _bytes.values.fold(0, (sum, bytes) => sum + bytes);

  /// The factor that scales these budgets to add up to [allowanceBytes].
  double factorFor(int allowanceBytes) =>
      total <= 0 ? 1 : allowanceBytes / total;

  /// These budgets scaled [by] one factor — none under its [floors] line,
  /// so an allowance below `floors.total` still adds up to `floors.total`.
  CacheBudgets scaledBy(double by) => CacheBudgets._(
    Map.unmodifiable({
      for (final entry in _bytes.entries)
        entry.key: MemoryAllowance.scaled(
          entry.value,
          floor: entry.key.floor,
          by: by,
        ),
    }),
  );

  /// These budgets scaled to add up to [allowanceBytes].
  CacheBudgets toAllowance(int allowanceBytes) =>
      scaledBy(factorFor(allowanceBytes));

  @override
  bool operator ==(Object other) =>
      other is CacheBudgets && mapEquals(other._bytes, _bytes);

  @override
  int get hashCode => Object.hashAll(
    [for (final line in CacheBudgetLine.values) _bytes[line]],
  );
}
