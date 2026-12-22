import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart';

import '../core/argb_channels.dart';
import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart';
import '../models/bitmap_tile_rewrite.dart';
import '../models/brush_frame_key.dart';
import '../models/tile_coord.dart';
import '../native/engine_cel_pixels.dart';
import '../native/engine_tile_ledger.dart';
import 'cel_source_effect_pass.dart';
import 'selection_clip.dart';

/// The six PIXEL VERBS the timeline's 색 편집 popover runs.
///
/// 🚨THE VERB IS ITS OWN FIELD, not the channel. It used to be:
/// `runPixelVerb(CelPixelChannel)`, where `.colour` meant 색 변환 and
/// `.alpha` meant 픽셀 삭제. That worked while there were two verbs and
/// broke the moment there were four — 색 삭제 and 픽셀 삭제 are both alpha
/// writes and differ only in WHICH pixels they take. One flag answering two
/// questions is the shape this project keeps finding bugs in.
enum CelPixelVerb {
  /// 대상 색 변환: RGB to the current colour where it is the target colour,
  /// alpha kept.
  ///
  /// 🗣️I-235 (유저 2026-12-21): 「대상 색 변환버튼추가. 내용은 선택한 색만
  /// 현재 색으로 변환함. 허용치 있고 미리보기 존재.」 — the target is a chip
  /// in its row (I-235-Q1: 「줄에 대상 색 칩을 둔다」).
  replaceTargetColour(CelPixelChannel.colour),

  /// 전체 색 변환: replace RGB with the current colour, keep alpha.
  replaceColour(CelPixelChannel.colour),

  /// Empty the drawing: alpha to 0 everywhere the region covers.
  clearPixels(CelPixelChannel.alpha),

  /// 2치화: alpha at or over the cut to 255, under it to 0 — the drawing's
  /// colour left as it is, its soft edge made hard.
  ///
  /// 🗣️I-13 (유저 2026-09-09): 「알파값을 없애는게 목적. 그림은 그대로지만
  /// 알파값없애서 RGB로서 재구현하는느낌」; the cut is the user's to set
  /// (09-11 「임계값 유저가 설정할수있게」), and the row stands right under
  /// 픽셀 비우기 (Q1 = a) — this enum's order is the list's.
  binarize(CelPixelChannel.alpha),

  /// Empty only the pixels that ARE the current colour.
  deleteColour(CelPixelChannel.alpha),

  /// Empty every pixel that is NOT the current colour.
  keepColour(CelPixelChannel.alpha);

  const CelPixelVerb(this.channel);

  final CelPixelChannel channel;

  /// Whether this verb picks its pixels by colour.
  bool get selectsByColour =>
      this == CelPixelVerb.replaceTargetColour ||
      this == CelPixelVerb.deleteColour ||
      this == CelPixelVerb.keepColour;

  /// Whether this verb works with the current colour — writes it (색 변환)
  /// or picks its pixels by it ([selectsByColour]). 픽셀 비우기 and 2치화
  /// do neither: they rewrite whatever alpha the region covers.
  ///
  /// 🗣️I-90 (유저 2026-10-10): 「픽셀비우기 버튼 위치가 색관련 버튼이랑
  /// 같이있는게 신경쓰임. 아래 픽셀쪽으로 이동. 위치는 해당항목 제일위」 — the
  /// 색 편집 list stands these with the colour, the rest with the pixels.
  bool get usesTheColour =>
      this == CelPixelVerb.replaceColour || selectsByColour;

  /// The selector for [argb] reaching [tolerance] bytes either side of it
  /// ([CelColorKey.tolerance]), or null for the verbs that take everything.
  ///
  /// ★THE SAME [CelColorKey] THE FX USES, on purpose. 유저 I-8 asked for one
  /// operation in two places — a button and an effect — and this is the
  /// single definition of "which pixels does that colour name", so the two
  /// cannot drift into two answers.
  ///
  /// ↩️TOLERANCE 0 WAS THE BUTTON'S WHOLE DESIGN until I-13-Q4 (유저
  /// 2026-10-16: 「색 삭제 · 색 유지의 허용차(지금 0 = 색이 똑같을 때만)」 —
  /// as a knob in the row, as 2치화's cut is). It had been 유저 2026-08-27
  /// (I-8-Q2): 「허용차 같은 고급설정은 fx의 색 제거 이펙트에서 하라하고
  /// 여기서는 간편하게만 하고싶음」. The knob's 0 is still that exact match.
  CelColorKey? selectorFor(int argb, {required int tolerance}) {
    if (!selectsByColour) {
      return null;
    }
    return CelColorKey(
      red: argbRed(argb),
      green: argbGreen(argb),
      blue: argbBlue(argb),
      tolerance: tolerance,
      amount: 1,
      operation: this == CelPixelVerb.keepColour
          ? CelKeyOperation.eraseOthers
          : CelKeyOperation.eraseMatches,
    );
  }
}

/// The kernel behind the two PIXEL verbs — 색 변환 (replace the drawing's
/// colour, keeping its alpha) and 픽셀 비우기 (empty the drawing, keeping
/// its shape's bytes) — and the RECIPE that undoes either one.
///
/// The two verbs are one operation with the channel swapped:
///
/// | verb    | overwrites | preserves | undo needs       |
/// |---------|------------|-----------|------------------|
/// | 색 변환 | R,G,B      | A         | the original RGB |
/// | 비우기  | A          | R,G,B     | the original A   |
///
/// ⛔UNDO IS A RECIPE, NEVER A SURFACE SNAPSHOT. The obvious undo — keep
/// the pre-edit [BitmapSurface] the way `BrushStrokeHistoryCommand` does —
/// is TILE-granular: one changed pixel makes a whole 256x256x4 = 256 KB
/// tile a new object, so a recolour across a selection of cels retains
/// tens of megabytes and pushes the rest of the session's history off the
/// byte budget. A recipe is pixel-granular and, in the overwhelmingly
/// common case, THREE BYTES:
///
/// - the drawing under the region was one flat colour (every line art cel,
///   and ALWAYS true from the second recolour onward, since the first one
///   made it flat) -> [UniformCelPixelRestore], one value;
/// - it repeated in stretches, which is what a drawing does along a row
///   -> [RunLengthCelPixelRestore], one value per run;
/// - it was a handful of colours, interleaved -> [PalettedCelPixelRestore],
///   one index byte per touched pixel;
/// - it was noise -> [RawCelPixelRestore], the channels themselves.
///
/// ⚠️THESE ARE NOT TRIED IN ORDER — the smallest is kept. A fixed order was
/// a guess (that anything a palette can index is best said by indices), and
/// the guess is wrong wherever the values repeat, which is most drawings.
/// [_RestoreBuilder.build] measures all of them against one ruler.
///
/// Redo needs nothing at all: the forward pass is deterministic, so it
/// simply runs again.
enum CelPixelChannel {
  /// R, G and B are overwritten; alpha is left exactly as it was.
  colour,

  /// Alpha is overwritten; R, G and B are left exactly as they were.
  ///
  /// The colour bytes stay under a zeroed alpha on purpose. They are
  /// invisible either way, and leaving them alone means the undo recipe
  /// carries ONE channel instead of four.
  alpha;

  /// How many bytes of one pixel this channel names.
  ///
  /// 🚨★★★**A SWITCH, NOT `== colour ? … : …`, AND THAT IS THE WHOLE
  /// POINT.** Every one of this enum's questions used to be a ternary, so
  /// a THIRD channel would have compiled in silence and answered every one
  /// of them as if it were [alpha] — one byte wide, at offset 3, taking
  /// every masked pixel. Nothing would have gone red; the pass would just
  /// have written the wrong byte. An exhaustive switch turns that into a
  /// compile error at each site, which is the only place it can be caught.
  ///
  /// ⚠️[CelPixelVerb] was already written this way (`switch (verb)` in
  /// `CelPixelOverwriteCommand.forVerb`) — this enum was the one that had
  /// not caught up.
  int get byteCount => switch (this) {
    CelPixelChannel.colour => 3,
    CelPixelChannel.alpha => 1,
  };

  /// The offset of channel byte [index] within a pixel's RGBA quad.
  int byteOffset(int index) => switch (this) {
    CelPixelChannel.colour => index,
    CelPixelChannel.alpha => 3,
  };

  /// Whether a pixel with NO ink still takes part — the reason is the one
  /// [celPixelParticipates] gives: an alpha write destroys the question
  /// "was there ink here", so undo could not tell an already-empty pixel
  /// from one this pass emptied.
  ///
  /// ⛔ONE ANSWER FOR TWO LANGUAGES. The engine's pass is told this as a
  /// flag rather than re-deriving it from the channel, so the rule lives
  /// here and only here — an exhaustive switch, like the two above, so a
  /// third channel has to state its answer.
  bool get takesEmptyPixels => switch (this) {
    CelPixelChannel.colour => false,
    CelPixelChannel.alpha => true,
  };
}

/// Whether a pixel takes part, given its CURRENT alpha and its mask
/// coverage.
///
/// 🚨The two channels answer differently, and the reason is whether undo
/// can ask the question again:
///
/// - [CelPixelChannel.colour] leaves alpha untouched, so "was there ink
///   here?" reads the same before and after. Fully transparent pixels are
///   therefore skipped — an invisible pixel needs no new colour, and
///   skipping it is what makes a line art recipe cover only the ink.
/// - [CelPixelChannel.alpha] destroys that very question. Undo would have
///   no way to tell a pixel that was already empty from one it emptied, so
///   every masked pixel takes part and the recipe records the zeroes too.
bool celPixelParticipates({
  required CelPixelChannel channel,
  required int alpha,
  required int maskValue,
  CelColorKey? selector,
  int red = 0,
  int green = 0,
  int blue = 0,
}) {
  if (maskValue == 0) {
    return false;
  }
  // ⛔A COLOUR write destroys what a selector reads, so its selector cannot
  // say who takes part: under a soft edge a pixel comes out neither the old
  // colour nor the new one, and no undo could name it again. All its ink
  // takes part, and the selector says which of it is written
  // ([_dartTileRewrite]).
  if (selector != null && channel.takesEmptyPixels) {
    // 🚨A SELECTOR NARROWS THE ALPHA VERB, AND UNDO SURVIVES IT — which is
    // the only reason it is allowed to.
    //
    // The paragraph above says a plain alpha pass must take EVERY masked
    // pixel, because writing alpha destroys the question "was there ink
    // here" and undo could not tell an already-empty pixel from one this
    // pass emptied. A colour selector reads R, G and B — and an alpha write
    // leaves those exactly as they were — so the undo pass re-asks the same
    // question of the same bytes and gets the same answer. The recipe's
    // positional walk therefore lines up pixel for pixel.
    //
    // ⛔THE SELECTOR MUST NOT READ ALPHA — [CelColorKey.erases] takes none,
    // and that is enforced by its signature rather than by remembering.
    // Even an "already empty, skip it" shortcut would make the undo walk
    // shorter than the forward one, and a positional recipe would then land
    // on the wrong pixels. A test caught exactly that.
    return selector.erases(red, green, blue);
  }
  // ⚠️The rule is [CelPixelChannel.takesEmptyPixels] — an exhaustive switch
  // on the enum, so a new channel must STATE its participation rule rather
  // than inheriting alpha's by falling off the end of a boolean. It lives
  // there rather than here because the engine's pass is told the same answer.
  return channel.takesEmptyPixels || alpha > 0;
}

/// What one cel needs in order to be put back exactly as it was.
///
/// Every variant restores the SAME pixels the forward pass touched, in the
/// same walk order, so the region and the channel are all the addressing
/// information any of them needs — no per-pixel coordinates are stored.
sealed class CelPixelRestore {
  const CelPixelRestore();

  /// Bytes this recipe holds, for the history manager's byte budget.
  int get estimatedRetainedBytes;

  /// How many pixels the pass touched — the length of the walk this recipe
  /// replays.
  ///
  /// ⚠️It was never asked before ABI 34, because every reader walked the
  /// recipe in lockstep with the pass and `readInto` never needed the end.
  /// The native undo expands the recipe to one entry per touched pixel
  /// BEFORE the pass runs, so it has to know how many there are — and a
  /// uniform recipe, which is one value, could not say.
  int get touchedPixelCount;

  /// Writes the original channel bytes of the [index]-th touched pixel
  /// into [into] (which is [CelPixelChannel.byteCount] long).
  void readInto(Uint8List into, int index);

  /// Every touched pixel's original bytes, end to end in walk order —
  /// [touchedPixelCount] entries of [byteCount].
  ///
  /// The native undo reads its recipe from inside C, which cannot call
  /// [readInto], so the recipe is laid flat once before the pass runs.
  /// ⛔Written in terms of [readInto] rather than once per shape: each shape
  /// already says "the i-th value" in one place, and a bulk form beside it
  /// would be a second answer to the same question.
  Uint8List expand(int byteCount) {
    final flat = Uint8List(touchedPixelCount * byteCount);
    final one = Uint8List(byteCount);
    for (var index = 0; index < touchedPixelCount; index += 1) {
      readInto(one, index);
      final at = index * byteCount;
      for (var byte = 0; byte < byteCount; byte += 1) {
        flat[at + byte] = one[byte];
      }
    }
    return flat;
  }

  /// How the engine's pass reads this recipe: [bytes], the entry for touched
  /// pixel `i` at `i * step`.
  ///
  /// Laid flat ([expand]) unless a shape can say it more cheaply — and the
  /// cheap answers are the COMMON ones: a uniform recipe is its one value
  /// stepped 0, a raw one is the buffer it already is, and runs are laid out
  /// a run at a time — where they are laid out at all: the engine's pass is
  /// handed them as runs ([celPassIncomingOf]).
  ({Uint8List bytes, int step}) streamFor(int byteCount) =>
      (bytes: expand(byteCount), step: byteCount);
}

/// Copies [count] bytes from [from] at [base] into the front of [into] —
/// what every [CelPixelRestore.readInto] does, written once.
///
/// ⛔**NOT `into.setRange(…)`, AND THE REASON IS MEASURED.** A recipe is
/// read ONCE PER TOUCHED PIXEL — 2.2 million times on a 1920x1080 undo —
/// and `setRange`'s fixed per-call cost dwarfs the one to three bytes it
/// moves.
///
/// 🧪`cel_pixel_pass_benchmark_test.dart`, whole-picture undo on 128px
/// tiles. ⚠️THE UNIT IS A RATIO, NOT MILLISECONDS: this machine runs other
/// lanes' gates, and the same code measured 23 and 39 ns/px an hour apart.
/// The FORWARD pass never calls this function, so `undo / forward` inside
/// ONE run is the load-free instrument. Median of 3-4 runs per arm:
///
/// | recipe read            | `setRange` | this loop |
/// |------------------------|-----------:|----------:|
/// | alpha, 1 byte          |      1.152 | **0.856** |
/// | colour, 3 bytes        |      0.934 | **0.866** |
/// | raw, 3 bytes at offset |      0.437 | **0.313** |
///
/// The arms do not overlap on any of the three.
///
/// 🚨The tell was the ASYMMETRY, not any absolute number: the alpha undo
/// cost MORE than its own forward pass — same walk, same write,
/// `_RestoreBuilder.add` instead of this — while moving a third of the
/// bytes a colour pass moves. A cost that does not shrink with the byte
/// count is a per-CALL cost.
void copyRestoreBytes(Uint8List into, Uint8List from, int base, int count) {
  for (var byte = 0; byte < count; byte += 1) {
    into[byte] = from[base + byte];
  }
}

/// Writes [count] copies of [value] end to end into [into] from [at],
/// doubling the copied span each step — a run costs log(count) copies, not
/// [count]. (The per-call cost [copyRestoreBytes] avoids is paid here once
/// per doubling, over spans that grow to the whole run.)
void _fillRepeated(Uint8List into, int at, Uint8List value, int count) {
  final span = count * value.length;
  if (span == 0) {
    return;
  }
  into.setRange(at, at + value.length, value);
  var filled = value.length;
  while (filled < span) {
    final chunk = filled <= span - filled ? filled : span - filled;
    into.setRange(at + filled, at + filled + chunk, into, at);
    filled += chunk;
  }
}

/// Every touched pixel held the SAME value — so the value alone is the
/// whole recipe.
///
/// This is the case that matters. Line art is flat black; a recolour makes
/// the region flat by definition, so every recolour after the first one
/// lands here no matter what the drawing started as.
final class UniformCelPixelRestore extends CelPixelRestore {
  const UniformCelPixelRestore(this.value, {required this.touchedPixelCount});

  /// The channel bytes, in channel order (3 for colour, 1 for alpha).
  final Uint8List value;

  /// ⚠️STORED, because a uniform recipe is ONE value and says nothing about
  /// how many pixels it stands for — see [CelPixelRestore.touchedPixelCount].
  @override
  final int touchedPixelCount;

  @override
  int get estimatedRetainedBytes => value.length;

  @override
  void readInto(Uint8List into, int index) {
    copyRestoreBytes(into, value, 0, value.length);
  }

  /// One value, stepped 0: the recipe that matters most is never laid out.
  @override
  ({Uint8List bytes, int step}) streamFor(int byteCount) =>
      (bytes: value, step: 0);
}

/// The region held few enough distinct values to name each by an index.
///
/// Cel painting is a palette medium — a drawing carries line, shadow and
/// highlight colours, not a continuum — so anything that is not flat
/// almost always lands here, at one byte per touched pixel instead of
/// three.
final class PalettedCelPixelRestore extends CelPixelRestore {
  const PalettedCelPixelRestore({required this.palette, required this.indices});

  /// Distinct values, packed end to end in channel order.
  final Uint8List palette;

  /// One palette index per touched pixel, in walk order.
  final Uint8List indices;

  @override
  int get estimatedRetainedBytes => palette.length + indices.length;

  @override
  int get touchedPixelCount => indices.length;

  @override
  void readInto(Uint8List into, int index) {
    final base = indices[index] * into.length;
    copyRestoreBytes(into, palette, base, into.length);
  }
}

/// The values REPEAT along the walk — so the recipe names each run once.
///
/// 🚨THE TIER THE OTHER THREE COULD NOT REACH, and the drawings that need
/// it are the ordinary ones. A palette index is one byte PER PIXEL however
/// few colours there are, and [RawCelPixelRestore] is the whole channel
/// per pixel — so a pass over a shaded cel with a couple of hundred
/// colours in it paid megabytes to say the same value over and over. A
/// drawing is not noise: line, fill and paper arrive in long stretches
/// along a row, which is exactly what a run says cheaply.
///
/// ⚠️It does not replace the palette. Runs lose to indices the moment the
/// values INTERLEAVE — a dither or a photograph makes every run one pixel
/// long, and then a run costs more than the value it stands for. That is
/// why [_RestoreBuilder] measures all of them and keeps the smallest
/// rather than trying them in a fixed order.
final class RunLengthCelPixelRestore extends CelPixelRestore {
  RunLengthCelPixelRestore({required this.values, required this.lengths})
    : assert(
        lengths.isNotEmpty,
        'a run-length recipe with no runs restores nothing.',
      );

  /// One value per run, packed end to end in channel order.
  final Uint8List values;

  /// How many touched pixels each run covers, in walk order.
  final Uint32List lengths;

  @override
  int get estimatedRetainedBytes => values.length + lengths.lengthInBytes;

  @override
  late final int touchedPixelCount = lengths.fold<int>(
    0,
    (sum, run) => sum + run,
  );

  /// Where the cursor stands: [_run] is the run holding pixel [_runStart].
  ///
  /// ⚠️A CURSOR, because every caller walks forward. [overwriteCelPixels]
  /// reads index 0, 1, 2 … in one pass, so the cursor advances one step per
  /// pixel and the whole read is linear. A caller that jumps BACKWARD (a
  /// second undo pass starting over) resets and re-walks — correct at any
  /// order, fast at the only order anyone uses.
  int _run = 0;
  int _runStart = 0;

  @override
  void readInto(Uint8List into, int index) {
    if (index < _runStart) {
      _run = 0;
      _runStart = 0;
    }
    while (_runStart + lengths[_run] <= index) {
      _runStart += lengths[_run];
      _run += 1;
    }
    copyRestoreBytes(into, values, _run * into.length, into.length);
  }

  /// A run at a time rather than a pixel at a time — [readInto]'s cursor
  /// walk, in bulk: what a raw recipe spelled from its runs is
  /// ([_RestoreBuilder.build]). ⚠️Real drawings land on runs (they beat a
  /// palette wherever values repeat along a row), and the engine's pass is
  /// handed those as they are ([celPassIncomingOf]), laid out by none.
  @override
  ({Uint8List bytes, int step}) streamFor(int byteCount) {
    final flat = Uint8List(touchedPixelCount * byteCount);
    var at = 0;
    for (var run = 0; run < lengths.length; run += 1) {
      final from = run * byteCount;
      _fillRepeated(
        flat,
        at,
        Uint8List.sublistView(values, from, from + byteCount),
        lengths[run],
      );
      at += lengths[run] * byteCount;
    }
    return (bytes: flat, step: byteCount);
  }
}

/// More distinct values than a palette can index — the channels are kept
/// as they were, one pixel after another in walk order.
final class RawCelPixelRestore extends CelPixelRestore {
  const RawCelPixelRestore(this.values, {required this.touchedPixelCount});

  /// Channel bytes for every touched pixel, in walk order.
  final Uint8List values;

  /// ⚠️STORED: [values] is `touchedPixelCount * byteCount` long, and this
  /// recipe never learns the byte count — [readInto] is handed it.
  @override
  final int touchedPixelCount;

  @override
  int get estimatedRetainedBytes => values.length;

  @override
  void readInto(Uint8List into, int index) {
    copyRestoreBytes(into, values, index * into.length, into.length);
  }

  @override
  ({Uint8List bytes, int step}) streamFor(int byteCount) =>
      (bytes: values, step: byteCount);
}

/// The largest palette [PalettedCelPixelRestore] may build. Beyond this an
/// index byte costs as much as the value it stands for.
const int _maxPaletteEntries = 256;

/// What one run's LENGTH costs, beside its value.
///
/// ⚠️Four, and it has to be four: a run is counted across the whole walk,
/// not within a tile, so a flat cel is one run of several million. A
/// 16-bit length would have to split those, which is a rule that buys
/// nothing — the split runs would each carry their value again.
const int _runLengthBytes = 4;

/// Collects the original values of the pixels a pass touches and decides,
/// at the end, which recipe shape says them most cheaply.
///
/// The four shapes are not guesses about the drawing — they are measured
/// while the forward pass walks the pixels it has to walk anyway, so
/// choosing between them costs one map lookup per pixel and no second
/// pass.
class _RestoreBuilder {
  _RestoreBuilder(this.byteCount);

  final int byteCount;

  /// 🚨THE UNIFORM PASS COSTS ONE COMPARISON PER PIXEL, and it is the case
  /// that actually happens.
  ///
  /// 유저 2026-08-27: 「타일 바뀌는게 실시간으로 보이는데 … 그냥 그렇게
  /// 가볍게하면 되는거아닌가?」. 🧪Measured on 1920×1080 flat line art:
  /// **371ms**, of which the pixel writing was **51ms** — 86% went into
  /// remembering. And what it remembered was `UniformCelPixelRestore`, THREE
  /// BYTES. The old code paid `Uint8List.fromList` per pixel unconditionally
  /// — 2.6 million allocations to discover that every value was the same one.
  ///
  /// So the builder stays optimistic: hold the first value, count, compare.
  /// The palette and raw structures are not even allocated until a SECOND
  /// distinct value turns up, and then the pixels skipped so far are filled
  /// in as copies of the first — the same bytes the old path would have
  /// built, arrived at without paying for them in the case that never needs
  /// them.
  ///
  /// 🚨★★★**AND THE PARAGRAPH ABOVE WAS ONLY HALF TRUE UNTIL 2026-09-09.**
  /// It reads as if the per-pixel allocation was gone. It was gone from the
  /// UNIFORM path only — every structure below was a `BytesBuilder(copy:
  /// false)`, which keeps the reference it is handed, so each of them had to
  /// be fed a fresh `Uint8List.fromList` per pixel. The forward pass reuses
  /// ONE scratch buffer, so that copy was not tidiness, it was required.
  ///
  /// And a second distinct value is not the rare case — it is the anti-
  /// aliased edge of any line the user drew. 🧪Measured, recolouring
  /// anti-aliased line art at 1920×1080 (2.1 Mpx): **280ms before, 118ms
  /// after**, with a byte-identical recipe (114,247 B both ways). The
  /// builders copy now, so the scratch buffer is handed over directly.
  ///
  /// ⛔**DO NOT PUT `copy: false` BACK.** With it, every entry aliases the
  /// one scratch buffer and the recipe records the LAST value repeated —
  /// three tests in `cel_pixel_overwrite_test` go red, which is how this
  /// comment came to be written rather than guessed at.
  Uint8List? _first;
  bool _uniform = true;

  late Map<int, int> _paletteIndexByKey;
  late BytesBuilder _palette;

  /// Cleared once the palette overflows — the paletted shape is out of the
  /// running from then on.
  bool _paletteOpen = true;
  int _count = 0;

  /// 🚨THE RUNS ARE THE ONE RECORD of what the touched pixels held, from
  /// the moment a second distinct value arrives: the raw and the paletted
  /// shapes are spelled from them at [build], the one that wins alone.
  /// 🔬5000×5000, three strokes of a 2000 px ink pen (2013 tiles), 픽셀
  /// 비우기 on this PC (2026-12-04, card whole-canvas-pixel-verbs-are-slow-
  /// on-a-5000-canvas): 2162 ms, nearly all of it a palette index kept per
  /// pixel as a Dart int — an alpha of a few values keeps the palette
  /// open, and the cel's every touched pixel grew a list to match.
  /// ↩️The raw bytes and the indices were built pixel by pixel beside the
  /// runs, whichever won.
  /// ⚠️Never cleared: unlike the palette these cannot overflow — a run per
  /// pixel is simply a bad answer, and [build] then picks a better one.
  final BytesBuilder _runValues = BytesBuilder();
  final List<int> _runLengths = [];
  int _lastRunKey = -1;

  /// Adds [length] touched pixels whose channel bytes are all the
  /// [byteCount] bytes of [from] at [at] — ONE pixel from the Dart pass, a
  /// whole RUN from the engine's.
  ///
  /// 🚨Runs are why a kernel's pass pays off. Fed one pixel at a time, this
  /// method cost as much as the pixel loop the kernel took over; fed a run,
  /// a flat cel costs one call per tile.
  void addRun(Uint8List from, int at, int length) {
    _count += length;
    if (_uniform) {
      final first = _first;
      if (first == null) {
        _first = Uint8List.fromList(
          Uint8List.sublistView(from, at, at + byteCount),
        );
        return;
      }
      var same = true;
      for (var byte = 0; byte < byteCount; byte += 1) {
        if (first[byte] != from[at + byte]) {
          same = false;
          break;
        }
      }
      if (same) {
        return;
      }
      _uniform = false;
      _openStructures(first, _count - length);
    }
    _addRunToStructures(Uint8List.sublistView(from, at, at + byteCount), length);
  }

  /// A second distinct value arrived: what the uniform stretch stood for,
  /// then on the slow way.
  void _openStructures(Uint8List first, int skipped) {
    final key = _keyOf(first, 0);
    _palette = BytesBuilder()..add(first);
    _paletteIndexByKey = {key: 0};
    // The uniform stretch that just ended IS the first run, however long it
    // was — the optimistic path never had to remember it pixel by pixel.
    _runValues.add(first);
    _runLengths.add(skipped);
    _lastRunKey = key;
  }

  /// The [byteCount] bytes of [value] at [at], as one number.
  int _keyOf(Uint8List value, int at) {
    var key = 0;
    for (var byte = 0; byte < byteCount; byte += 1) {
      key = (key << 8) | value[at + byte];
    }
    return key;
  }

  /// [length] more pixels on the current run, or the start of the next one.
  void _extendRun(int key, Uint8List value, int length) {
    if (key == _lastRunKey) {
      _runLengths[_runLengths.length - 1] += length;
      return;
    }
    _lastRunKey = key;
    _runValues.add(value);
    _runLengths.add(length);
  }

  void _addRunToStructures(Uint8List value, int length) {
    final key = _keyOf(value, 0);
    // ⚠️BEFORE the palette's early return: runs are measured even after the
    // palette has overflowed, and that is the whole point — a drawing with
    // more than 256 colours is exactly the drawing the old ladder had to
    // answer with four bytes a pixel.
    _extendRun(key, value, length);
    final byKey = _paletteIndexByKey;
    if (!_paletteOpen || byKey.containsKey(key)) {
      return;
    }
    if (byKey.length == _maxPaletteEntries) {
      _paletteOpen = false;
      byKey.clear();
      return;
    }
    byKey[key] = byKey.length;
    _palette.add(value);
  }

  /// Null when the pass touched nothing.
  ///
  /// 🚨★★★**THE SMALLEST WINS — it is not a ladder any more.** It used to
  /// be an ordered fallback (uniform, else paletted, else raw), and that
  /// order encoded a guess: that anything a palette can index is best said
  /// by indices. The guess is wrong wherever the values REPEAT, which is
  /// most drawings — a palette index is one byte per pixel however few
  /// colours there are. Every shape is measured against the same ruler now
  /// ([CelPixelRestore.estimatedRetainedBytes]) and the cheapest is kept.
  ///
  /// ⚠️Measured by the sizes they would be, not by building all of them: a
  /// whole-cel pass's raw buffer is megabytes, and materializing it only to
  /// find it lost would be the expensive half of the work.
  CelPixelRestore? build() {
    if (_count == 0) {
      return null;
    }
    if (_uniform) {
      return UniformCelPixelRestore(_first!, touchedPixelCount: _count);
    }
    if (_paletteOpen && _paletteIndexByKey.length == 1) {
      return UniformCelPixelRestore(
        _palette.toBytes(),
        touchedPixelCount: _count,
      );
    }
    final runBytes = _runLengths.length * (byteCount + _runLengthBytes);
    final paletteBytes = _paletteOpen ? _palette.length + _count : null;
    final rawBytes = _count * byteCount;
    final runs = RunLengthCelPixelRestore(
      values: _runValues.toBytes(),
      lengths: Uint32List.fromList(_runLengths),
    );
    if (runBytes <= rawBytes && (paletteBytes == null || runBytes <= paletteBytes)) {
      return runs;
    }
    if (paletteBytes != null && paletteBytes <= rawBytes) {
      return PalettedCelPixelRestore(
        palette: _palette.toBytes(),
        indices: _indicesOf(runs),
      );
    }
    return RawCelPixelRestore(
      runs.streamFor(byteCount).bytes,
      touchedPixelCount: _count,
    );
  }

  /// Each touched pixel's index into the palette, spelled from [runs].
  Uint8List _indicesOf(RunLengthCelPixelRestore runs) {
    final indices = Uint8List(_count);
    var at = 0;
    for (var run = 0; run < runs.lengths.length; run += 1) {
      final length = runs.lengths[run];
      final index = _paletteIndexByKey[_keyOf(runs.values, run * byteCount)]!;
      indices.fillRange(at, at + length, index);
      at += length;
    }
    return indices;
  }
}

/// The tiles one pass covers, and the selection over them.
///
/// A `null` [clip] means every pixel of each tile is covered — the "범위는
/// 전체" case, which is the default gesture. Otherwise the selection says
/// how much of each pixel: on the engine's grid the mask it made there
/// ([SelectionClip.maskOnEngine]), the pass reading 0 past its box; off it
/// a tile's window of it ([SelectionClip.maskFor]).
///
/// ↩️Till 2026-11-14 the walk handed each tile its mask's bytes, sliced out
/// of one the CPU made of the whole selection at every press — and on the
/// engine's grid glued back into one plane and handed up.
///
/// ⛔TILE-GRANULAR ON PURPOSE, not pixel-granular. A whole-canvas pass over
/// a shipping cel visits ~4 million pixels; handing those over one callback
/// at a time spends more time on the calls than on the pixels. The walk
/// names tiles, the kernel loops inside them.
///
/// TILE-MAJOR, and the walk ORDER is a contract: a recipe stores values
/// positionally, so the undo pass must visit the same tiles in the same
/// sequence. Walking tiles (rather than destination rows) is also what keeps
/// the pass off the per-pixel [TileCoord] allocation and map lookup that
/// made whole-picture lifts quadratic — the lesson
/// `gatherMaskedSurfacePixels` records at length.
typedef CelPixelWalk = ({List<TileCoord> tiles, SelectionClip? clip});

/// Applies [channel] over [surface] wherever [walk] reaches, writing
/// [value] (blended by mask coverage) and returning the new surface
/// together with the recipe that undoes it.
///
/// [value] holds the channel's bytes: three for colour, one for alpha.
/// Passing a [restore] instead replays an earlier pass's original values —
/// that is the undo, and it runs through this very function so the two
/// directions cannot drift apart.
///
/// [threshold], forward only, is 2치화's cut: 0 writes [value] to every
/// pixel that takes part; otherwise a channel byte at or over it takes
/// [value] and one under it takes 0. ⛔It never decides WHICH pixels take
/// part — [celPixelParticipates] reads no alpha, and that is what lets the
/// undo walk the same pixels after the alpha has changed.
({BitmapSurface surface, CelPixelRestore? restore}) overwriteCelPixels({
  required BitmapSurface surface,
  required CelPixelChannel channel,
  required CelPixelWalk walk,
  Uint8List? value,
  CelPixelRestore? restore,
  CelColorKey? selector,
  int threshold = 0,
}) {
  final pass = _passOf(surface, channel, value, restore, selector, threshold);
  return _overwrite(
    pass,
    surface,
    walk,
    ways: (
      done: (overwritten) => overwritten,
      onTheEngine: (walked, clip) {
        final record = CelPassLandsAgain._(walked, pass, clip);
        final ledger = EngineTileLedger.instance;
        return _landed(surface, record._run(ledger), pass, record, ledger);
      },
    ),
  );
}

/// [overwriteCelPixels] with no wait for the GPU here: on the engine the
/// pass is handed the engine's thread, which waits for none of it either,
/// and the cel is landed once it is told (`GpuCelPixels.ran`) — its tiles'
/// slots held till then ([EngineTileLedger.heldTill]). The very pass; the
/// engine's door alone differs. Off the engine, [overwriteCelPixels].
///
/// 🚨WHY (card the-ui-isolate-still-waits-for-the-gpu-in-places W3,
/// 2026-11-25): a cel's pass stood a turn of the UI isolate for the GPU
/// twice — for the counts that place each tile's pixels, and for the runs
/// they held. 색 편집's work ahead (F-615) runs a cel a turn.
Future<({BitmapSurface surface, CelPixelRestore? restore})>
overwriteCelPixelsOnceTold({
  required BitmapSurface surface,
  required CelPixelChannel channel,
  required CelPixelWalk walk,
  Uint8List? value,
  CelPixelRestore? restore,
  CelColorKey? selector,
  int threshold = 0,
}) {
  final pass = _passOf(surface, channel, value, restore, selector, threshold);
  final ledger = EngineTileLedger.instance;
  return _overwrite(
    pass,
    surface,
    walk,
    ways: (
      done: Future.value,
      onTheEngine: (walked, clip) async {
        final mask = clip?.maskOnEngine();
        return _landed(
          surface,
          await ledger.heldTill(
            (hold) => _ran(
              hold,
              ledger.pool,
              walked,
              mask,
              pass,
              by: EngineCelPixels.pass.ran,
            ),
          ),
          pass,
          CelPassLandsAgain._(walked, pass, clip),
          ledger,
        );
      },
    ),
  );
}

/// What a pass over a cel answers: the cel it left, and the recipe that
/// undoes it.
typedef _Overwritten = ({BitmapSurface surface, CelPixelRestore? restore});

/// The two ways [_overwrite] ends — [done] with a pass it made itself, or
/// [onTheEngine] over the tiles walked and the selection whose mask they
/// lie under — each answering as its caller does: at once, or once told.
typedef _Ways<P> = ({
  P Function(_Overwritten overwritten) done,
  P Function(List<_Walked> walked, SelectionClip? clip) onTheEngine,
});

/// [pass] over [surface] wherever [walk] reaches — in Dart off the engine,
/// nothing where the walk meets no tile, and else by the engine
/// ([_Ways.onTheEngine]): the one body [overwriteCelPixels] and
/// [overwriteCelPixelsOnceTold] share, which differ by their engine's door
/// and hold alone.
P _overwrite<P>(
  _Pass pass,
  BitmapSurface surface,
  CelPixelWalk walk, {
  required _Ways<P> ways,
}) {
  if (!_onTheEngine(surface)) {
    return ways.done(_overwriteInDart(surface, walk, pass));
  }
  final walked = _walkedOf(surface, walk);
  if (walked.isEmpty) {
    return ways.done((surface: surface, restore: null));
  }
  return ways.onTheEngine(walked, walk.clip);
}

/// The pass [overwriteCelPixels] states, its asserts said.
_Pass _passOf(
  BitmapSurface surface,
  CelPixelChannel channel,
  Uint8List? value,
  CelPixelRestore? restore,
  CelColorKey? selector,
  int threshold,
) {
  assert(
    (value == null) != (restore == null),
    'overwriteCelPixels writes either a flat value (forward) or a recipe '
    '(undo) — never both, never neither.',
  );
  assert(
    value == null || value.length == channel.byteCount,
    'value must carry exactly the channel bytes.',
  );
  assert(
    threshold == 0 || restore == null,
    'an undo assigns its recipe — a cut has nothing to say to it.',
  );
  return (
    channel: channel,
    tileSize: surface.tileSize,
    value: value,
    restore: restore,
    selector: selector,
    threshold: threshold,
    builder: value == null ? null : _RestoreBuilder(channel.byteCount),
  );
}

bool _onTheEngine(BitmapSurface surface) =>
    surface.tileSize == gpuTileSide && !debugCelPixelsInDart;

/// The pass in Dart over [walk]: a grid the engine does not hold, and the
/// reference the engine's is held to.
({BitmapSurface surface, CelPixelRestore? restore}) _overwriteInDart(
  BitmapSurface surface,
  CelPixelWalk walk,
  _Pass pass,
) {
  final builder = pass.builder;
  final rewrite = _dartTileRewrite(pass);
  final (:tiles, :clip) = walk;
  final side = surface.tileSize;

  final rebuilt = <TileCoord, BitmapTile>{};
  for (final coord in tiles) {
    // Absent tile: nothing has ever been drawn here, so 색 변환 has no
    // colour to replace and 비우기 has nothing to empty. It stays absent
    // rather than materializing 256 KB of zeroes.
    final tile = surface.tileAt(coord);
    if (tile == null) {
      continue;
    }
    final mask = clip?.maskFor(
      left: coord.x * side,
      top: coord.y * side,
      width: side,
      height: side,
    );
    final rewritten = rewrite(tile, mask);
    if (rewritten != null) {
      rebuilt[coord] = rewritten;
    }
  }

  return (
    surface: surface.withRebuiltTiles(rebuilt),
    restore: rebuilt.isEmpty ? null : builder?.build(),
  );
}

/// Test seam: the pass in Dart on the app's grid too — the reference
/// `a_colour_verb_runs_on_the_engine_test.dart` holds the engine's to.
@visibleForTesting
bool debugCelPixelsInDart = false;

/// A tile the walk reached.
typedef _Walked = ({TileCoord coord, BitmapTile tile});

/// The tiles of [surface] [walk] reaches, in its order: those it has.
List<_Walked> _walkedOf(BitmapSurface surface, CelPixelWalk walk) => [
  for (final coord in walk.tiles)
    if (surface.tileAt(coord) case final tile?) (coord: coord, tile: tile),
];

/// The pass on the engine (flip lane ⓒ): the law in the kernel
/// (rust/src/kernels/cel_pixel), over the tiles where the pool has them,
/// under the mask the walk's selection made there — each tile a pixel of
/// took part in landing as a new one and nothing read back. The RECIPE
/// stays here: the kernel hands back what the pixels held as RUNS and
/// [_RestoreBuilder] — the one place a recipe's shape is chosen — takes
/// them a run at a time, so the compression is never written twice (the
/// card's fork ②, from when the kernel was C's: the kernel speaks the
/// bytes, Dart compresses). [passed] is what the kernel left of [surface]'s
/// tiles, landed as [record] lands it and kept made again by it; freed
/// here.
///
/// 🚨LANDED ON THE LEDGER THE PASS RAN ON ([ledger]) — a pass told with
/// no wait here ([overwriteCelPixelsOnceTold]) lands a wait after it ran,
/// and the app's ledger is the next engine's once the app let that one
/// go: what the kernel left there, landed on the next one's pool, is
/// refused by name as work of two engines, and told as a refusal of the
/// app's (`EngineRefusals`); on its own it is the let-go engine's, and
/// told of no more (card the-screen-stands-again-but-the-apps-own-
/// pictures-do-not, 관제 2026-12-01 09:51: 「기다린 뒤 지금의 엔진을
/// 묻는」 자리를 가족으로 닫는다). ↩️[CelPassLandsAgain._land] asked the
/// app's ledger again.
/// ⚠️NO PIN KEEPS THIS: the app lets go only of an engine whose device
/// is gone, and a gone device refuses the pass's own wait first — a test
/// cannot stand between a pass told and its landing.
({BitmapSurface surface, CelPixelRestore? restore}) _landed(
  BitmapSurface surface,
  GpuCelPassed passed,
  _Pass pass,
  CelPassLandsAgain record,
  EngineTileLedger ledger,
) {
  try {
    _keepWhatTheyHeld(passed.runs, pass);
    final rebuilt = <TileCoord, BitmapTile>{
      for (final (:coord, landed: (change: _, :tile))
          in record._land(passed, ledger: ledger, kept: true))
        coord: ?tile,
    };
    return (
      surface: surface.withRebuiltTiles(rebuilt),
      restore: pass.builder?.build(),
    );
  } finally {
    passed.free();
  }
}

/// A pass's landing — [_pass] over [_walked], under [_clip]'s mask where
/// there is one — and that very pass made again ([LandsAgain]) on the
/// engine the app stands on once the one it was made on is gone: a colour
/// verb's, its undo's.
///
/// 🗣️유저 2026-11-21 (cel-originals-are-held-twice-in-ram-and-on-the-gpu-Q4):
/// 「Q2 대로 끝까지 — 기록이 있는 타일은 RAM 사본을 안 만든다」 · 「최대한
/// 사본안만드는게 중요」. It runs the WHOLE walk again, whichever of its
/// tiles were lost: an undo's recipe is addressed by the pixels that take
/// part along the walk, in its order ([_TileRewrite]) — a walk of fewer
/// tiles would read another tile's values. ⚖️What it keeps alive beside:
/// the tiles it walked as they were — those it changed, which the ledger
/// keeps as long as the tiles it landed on (`_Slot.under`,
/// engine_tile_ledger.dart), and the rest, the cel's still till it is
/// drawn on — and the value or the recipe, a few bytes or the undo's own.
/// ↩️Till 2026-11-26 a rest copied each tile it landed, and one lost
/// before then read as nothing: it was landed on no tile.
final class CelPassLandsAgain implements LandsAgain {
  CelPassLandsAgain._(this._walked, _Pass pass, this._clip)
    : _pass = (
        channel: pass.channel,
        tileSize: pass.tileSize,
        value: pass.value,
        restore: pass.restore,
        selector: pass.selector,
        threshold: pass.threshold,
        // Made again, it tells no recipe: its first run did.
        builder: null,
      );

  final List<_Walked> _walked;
  final _Pass _pass;
  final SelectionClip? _clip;

  /// The pass on [ledger]'s engine, waited for: what the kernel left of
  /// the walk, for [_land] to land there.
  GpuCelPassed _run(EngineTileLedger ledger) => ledger.held(
    (hold) => _ran(
      hold,
      ledger.pool,
      _walked,
      _clip?.maskOnEngine(),
      _pass,
      by: EngineCelPixels.pass.run,
    ),
  );

  /// [passed]'s tiles landed on [ledger], the one its pass ran on, each over
  /// the tile it was walked from — this kept with each tile it makes
  /// where [kept] — with where each lies.
  List<({TileCoord coord, LandedTile landed})> _land(
    GpuCelPassed passed, {
    required EngineTileLedger ledger,
    required bool kept,
  }) {
    final walked = {for (final one in _walked) one.coord: one.tile};
    final coords = [
      for (final (:column, :row) in passed.tiles) TileCoord(x: column, y: row),
    ];
    final asks = <TileAsk>[
      for (final coord in coords)
        (column: coord.x, row: coord.y, under: walked[coord]),
    ];
    final landed = ledger.land(
      asks,
      by: (pool, cel, asked) =>
          passed.land(pool, cel, asks.length - asked.length, asked),
      ofTheHand: true,
      // The pass folded each new tile's box (`Passed::land`).
      tellsInk: true,
      again: kept ? this : null,
    );
    return [
      for (final (at, coord) in coords.indexed)
        (coord: coord, landed: landed[at]),
    ];
  }

  @override
  List<LandedTile> again(List<TileAsk> asks) {
    final ledger = EngineTileLedger.instance;
    final passed = _run(ledger);
    try {
      final landed = {
        for (final (:coord, :landed)
            in _land(passed, ledger: ledger, kept: false))
          coord: landed,
      };
      return [
        for (final (:column, :row, under: _) in asks)
          landed[TileCoord(x: column, y: row)] ??
              (change: GpuChange.same, tile: null),
      ];
    } finally {
      passed.free();
    }
  }

  /// Nothing of its own: the tiles it walked are tiles, the value a
  /// colour's few bytes, and the recipe the undo's, on the undo's row
  /// ([CelPixelRestore.estimatedRetainedBytes]) — ⏳and on none once that
  /// step is let go before the tiles this stands for.
  @override
  void countHeld(void Function(Object what, int bytes) count) {}
}

/// [pass] over [walked] by the engine's door [by], the box of them a cel
/// of the kernel's with a gap wherever the walk did not go.
T _ran<T>(
  TileHold hold,
  GpuPool pool,
  List<_Walked> walked,
  GpuMask? mask,
  _Pass pass, {
  required _PassesBy<T> by,
}) {
  final grid = hold.gridOf(BrushFrameKey.noCel, {
    for (final one in walked) one.coord: one.tile,
  });
  final (:channel, :value, :restore, :selector, :threshold) = (
    channel: pass.channel,
    value: pass.value,
    restore: pass.restore,
    selector: pass.selector,
    threshold: pass.threshold,
  );
  final (:base, :stride) = _addressOf(channel);
  return by(
    pool,
    grid.x0,
    grid.y0,
    grid.columns,
    grid.rows,
    grid.tiles,
    channel: (
      bytes: channel.byteCount,
      base: base,
      stride: stride,
      takesEmpty: channel.takesEmptyPixels,
    ),
    incoming: celPassIncomingOf(value, restore, channel.byteCount),
    mask: mask,
    selector: selector == null ? null : _selectorOf(selector),
    threshold: threshold,
  );
}

/// What the pixels taking part in a pass take on the engine ([_ran]): its
/// [value] going forward; an undo's [restore] by its runs where it keeps
/// runs — 🔬not laid out, why: `Incoming::Runs`
/// (rust/src/kernels/cel_pixel/mod.rs) —, and else laid out
/// ([CelPixelRestore.streamFor]), a channel of [byteCount].
@visibleForTesting
GpuCelIncoming celPassIncomingOf(
  Uint8List? value,
  CelPixelRestore? restore,
  int byteCount,
) {
  switch (restore) {
    case null:
      return GpuCelValue(value!);
    case RunLengthCelPixelRestore(:final values, :final lengths):
      return GpuCelRuns(values, lengths);
    default:
      final stream = restore.streamFor(byteCount);
      return GpuCelRecipe(
        stream.bytes,
        step: stream.step,
        count: restore.touchedPixelCount,
      );
  }
}

/// The engine's door a pass goes by ([_ran]): `GpuCelPixels.run`,
/// waited for, or `ran`, told.
typedef _PassesBy<T> =
    T Function(
      GpuPool pool,
      int x0,
      int y0,
      int columns,
      int rows,
      List<GpuTile?> tiles, {
      required GpuCelChannel channel,
      required GpuCelIncoming incoming,
      GpuMask? mask,
      GpuCelSelector? selector,
      int threshold,
    });

/// [key] as the kernel takes it: the tables of what it NAMES, whether it
/// erases that or the rest being the verb's to say.
GpuCelSelector _selectorOf(CelColorKey key) {
  final (:red, :green, :blue, restores: _, alphaMaps: _) = keyRgbaTablesOf([
    CelColorKey(
      red: key.red,
      green: key.green,
      blue: key.blue,
      tolerance: key.tolerance,
      amount: key.amount,
      operation: CelKeyOperation.eraseMatches,
    ),
  ]).single;
  return (
    red: red,
    green: green,
    blue: blue,
    keepsMatches: key.operation == CelKeyOperation.eraseOthers,
  );
}

/// [runs], the kernel's ([GpuCelPassed.runs]), told to [pass]'s recipe.
void _keepWhatTheyHeld(Uint32List runs, _Pass pass) {
  final builder = pass.builder;
  if (builder == null) {
    return;
  }
  final value = Uint8List(builder.byteCount);
  for (var at = 0; at < runs.length; at += 2) {
    for (var byte = 0; byte < value.length; byte += 1) {
      value[byte] = (runs[at] >> (8 * byte)) & 0xFF;
    }
    builder.addRun(value, 0, runs[at + 1]);
  }
}

/// One tile of the pass: the rewritten tile, or null when nothing in it
/// took part. It carries its running walk index — the only addressing a
/// recipe has.
typedef _TileRewrite = BitmapTile? Function(BitmapTile tile, Uint8List? mask);

/// One pass, named once: everything both routes read.
typedef _Pass = ({
  CelPixelChannel channel,
  int tileSize,
  Uint8List? value,
  CelPixelRestore? restore,
  CelColorKey? selector,
  int threshold,
  _RestoreBuilder? builder,
});

/// The pass in Dart: the reference
/// `a_colour_verb_runs_on_the_engine_test.dart` holds the kernel to, byte
/// for byte, and what a grid the engine does not hold runs.
_TileRewrite _dartTileRewrite(_Pass pass) {
  final (
    :channel,
    :tileSize,
    :value,
    :restore,
    :selector,
    :threshold,
    :builder,
  ) = pass;
  final byteCount = channel.byteCount;
  final original = Uint8List(byteCount);
  final incoming = Uint8List(byteCount);
  if (value != null) {
    incoming.setAll(0, value);
  }
  final pixelCount = tileSize * tileSize;
  var index = 0;
  return (tile, mask) => rewriteTileLazily(tile, tileSize, (view) {
    // 🚨THE LOOP CHECKS LOCALS OF ITS OWN FUNCTION (I-57, 2026-10-14): the
    // mask and the recipe are captures, and a capture checked inside a loop
    // is read past its check by the AOT compiler — a null one kills the
    // release build
    // (`a_value_checked_in_a_loop_is_read_through_a_local_test`).
    final coverage = mask;
    final recipe = restore;
    // 대상 색 변환 going forward: the one ink a colour write is for, the rest
    // of the walk left as it is ([celPixelParticipates]).
    final writtenAlone = recipe == null && !channel.takesEmptyPixels
        ? selector
        : null;
    Uint8List? out;
    for (var pixel = 0; pixel < pixelCount; pixel += 1) {
      final maskValue = coverage == null ? 255 : coverage[pixel];
      final offset = pixel * 4;
      if (!celPixelParticipates(
        channel: channel,
        alpha: view[offset + 3],
        maskValue: maskValue,
        selector: selector,
        red: view[offset],
        green: view[offset + 1],
        blue: view[offset + 2],
      )) {
        continue;
      }
      for (var byte = 0; byte < byteCount; byte += 1) {
        original[byte] = view[offset + channel.byteOffset(byte)];
      }
      builder?.addRun(original, 0, 1);
      if (recipe != null) {
        // ⛔A recipe shorter than its walk was built over some other
        // surface. The kernel's pass has to refuse it — reading on there
        // reads past what it was given — so this one refuses it too,
        // or the two passes would answer one malformed undo differently.
        if (index >= recipe.touchedPixelCount) {
          throw StateError(
            'the recipe holds ${recipe.touchedPixelCount} pixels and the '
            'walk it replays goes past them',
          );
        }
        recipe.readInto(incoming, index);
      }
      index += 1;
      if (writtenAlone != null &&
          !writtenAlone.erases(
            view[offset],
            view[offset + 1],
            view[offset + 2],
          )) {
        continue;
      }
      out ??= Uint8List.fromList(view);
      for (var byte = 0; byte < byteCount; byte += 1) {
        // 2치화: under the cut takes 0 — [overwriteCelPixels]' threshold,
        // which an undo is never handed.
        final target = threshold > 0 && original[byte] < threshold
            ? 0
            : incoming[byte];
        out[offset + channel.byteOffset(byte)] =
            // 🚨UNDO WRITES, IT DOES NOT BLEND. The recipe already holds
            // what the pixel was, so putting it back is a plain assignment
            // at every coverage. Running the recipe through the blend
            // instead only converges toward the original and never reaches
            // it — a feathered recolour of flat black came back as
            // [55, 61, 67] rather than [10, 20, 30], and a second undo
            // would have drifted again.
            recipe != null || maskValue == 255
            ? target
            // Forward, partial coverage blends the VALUE, so a feathered
            // edge fades between the old colour and the new one while the
            // drawing's own alpha — its shape — is left alone.
            : _blend(original[byte], target, maskValue);
      }
    }
    return out;
  });
}

/// [channel]'s bytes as a kernel addresses them: byte i at base + i × stride.
({int base, int stride}) _addressOf(CelPixelChannel channel) {
  final byteCount = channel.byteCount;
  final base = channel.byteOffset(0);
  final stride = byteCount == 1 ? 0 : channel.byteOffset(1) - base;
  assert(() {
    for (var byte = 0; byte < byteCount; byte += 1) {
      if (channel.byteOffset(byte) != base + byte * stride) {
        return false;
      }
    }
    return true;
  }(), 'a kernel addresses channel byte i at base + i * stride');
  return (base: base, stride: stride);
}

/// `older + (incoming - older) * coverage / 255`, in the integer mul-div-255
/// idiom the lift's soft mask already uses.
int _blend(int older, int incoming, int coverage) {
  final scaled = incoming * coverage + older * (255 - coverage) + 128;
  return (scaled + (scaled >> 8)) >> 8;
}
