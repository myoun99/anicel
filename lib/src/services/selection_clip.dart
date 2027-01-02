import 'dart:async' show unawaited;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:gpu_engine/gpu_engine.dart' show GpuMask;

import '../models/dirty_region.dart';
import '../models/pasteboard_bounds.dart';
import '../native/engine_selection_masks.dart';
import 'canvas_selection.dart';
import 'canvas_selection_region.dart';

/// 🚨★★★WHAT IS DRAWN IN A SELECTION IS CUT BY ONE EDGE, whichever tool drew
/// it (brush-fidelity-Q11 · Q12, 유저 2026-10-18: 「도형 · 채우기도 같은 문으로
/// 자른다」 · 「브러시 · 지우개도 같은 문으로 자른다」).
///
/// A held picture took the selection at its 확장 · 페더 · AA and everything
/// else at the centre-sampled outline, so one marquee had two edges. Every
/// road that cuts a drawing holds one of these now: the live stroke's
/// rasterizer, the commit funnel, a fill, a shape, the door a held picture
/// lands through.
///
/// ⛔A region is not a clip, so a road cannot be handed the bare outline by
/// forgetting. [SelectionClip.outline] says so out loud, and only for what
/// never had a softness: the edge of a sheet window's paper.
sealed class SelectionClip {
  const SelectionClip();

  /// [region] as a selection reads, at its [options], inside the pasteboard
  /// [wall] — the same clip for as long as [region] is asked at that
  /// softness inside that wall, so what it makes on the engine
  /// ([maskOnEngine]) is made once for every verb under the selection.
  ///
  /// ↩️Till 2026-11-14 each asking made a clip of its own — every stroke,
  /// fill and stamp under one selection had the engine make its mask again.
  ///
  /// ↩️And a selection with no softness asked of it was its own outline,
  /// read past the [wall] — harmless while it only cut what lands on a
  /// surface that stops there, but a lift takes the box it reads over, and a
  /// colour verb walks a tile's window of it, and both read the wall's
  /// (`selectionMaskOnPasteboard`). One reading for every softness now.
  factory SelectionClip.of(
    CanvasSelectionRegion region, {
    required PasteboardWall wall,
    required SelectionMaskOptions options,
  }) {
    final kept = _kept[region];
    if (kept != null &&
        kept.wall == wall &&
        kept.options.growPx == options.growPx &&
        kept.options.featherPx == options.featherPx &&
        kept.options.antiAlias == options.antiAlias) {
      return kept.clip;
    }
    final clip = _ReadClip(region, wall: wall, options: options);
    _kept[region] = (wall: wall, options: options, clip: clip);
    return clip;
  }

  /// The clip [SelectionClip.of] made last of each region.
  static final _kept =
      Expando<
        ({
          PasteboardWall wall,
          SelectionMaskOptions options,
          SelectionClip clip,
        })
      >();

  /// [region]'s own outline, every pixel in or out by its centre.
  factory SelectionClip.outline(CanvasSelectionRegion region) =>
      _OutlineClip(region);

  /// Every pixel of [box], whole: what a lift takes over the ink of the
  /// tiles a selection takes whole (`liftTakingWholeTiles`). Those tiles
  /// meet no edge of the selection — its mask takes every inked pixel of
  /// theirs whole —, so this takes what the selection would there, with
  /// no selection read, over a box of its own: the engine's lift gathers
  /// over its mask's box (H108, 브러시/렌더링 2026-12-01 03:11 ⓑ — 「전부
  /// 덮는 마스크 OK」).
  factory SelectionClip.whole(
    ({int left, int top, int width, int height}) box,
  ) => _WholeClip(box);

  /// What [clip] selects over [box] — a part of its box —, and no more: a
  /// move's lift over the ink under a selection (`buildSelectionLiftDabs`),
  /// which gathers over its mask's box, reads the selection there alone.
  /// Made on the engine as the window of [clip]'s own mask there
  /// ([EngineSelectionMasks.window]) — the selection's bytes, not a second
  /// reading of it.
  ///
  /// 🗣️H108 (a-transform-drag-reads-the-whole-selection-box, 브러시/렌더링
  /// 2026-12-01 14:05 — 「들기가 선택 전체 상자가 아니라 잉크가 있는 상자의
  /// 창을 읽게」).
  factory SelectionClip.window(
    SelectionClip clip,
    ({int left, int top, int width, int height}) box,
  ) => _WindowClip(clip, box);

  /// What both [clip] and [other] take, each pixel as much of it as the two
  /// together leave: a sheet's selection in what a window of it keeps. Null
  /// where the two meet nowhere.
  static SelectionClip? both(SelectionClip clip, SelectionClip other) {
    final (a, b) = (clip.box, other.box);
    if (a == null || b == null) {
      return null;
    }
    final left = math.max(a.left, b.left);
    final top = math.max(a.top, b.top);
    final right = math.min(a.left + a.width, b.left + b.width);
    final bottom = math.min(a.top + a.height, b.top + b.height);
    return right <= left || bottom <= top
        ? null
        : _BothClip(clip, other, (
            left: left,
            top: top,
            width: right - left,
            height: bottom - top,
          ));
  }

  /// Every pixel this clip can select — the box of the whole reading, what
  /// [maskOnEngine] is made over and a lift takes (`liftSelectionPixels`);
  /// null where it can select none.
  ({int left, int top, int width, int height})? get box;

  /// Whether any of [pixels] can be selected — false only when none can, so
  /// what answers false may be skipped without changing one byte the mask
  /// lets through.
  bool mayCover(DirtyRegion pixels);

  /// Whether this clip takes every pixel of [pixels] WHOLE — false where
  /// any of them it takes part of, or none of: a pixel takes whole where
  /// its byte is 255, or any byte at all where [anyByte] (a lift that takes
  /// a pixel it covers at all wholly — `takeWholePixels`).
  ///
  /// Read off [maskFor], the one maker of what a selection takes: not a
  /// second reckoning of the outline, which would be the CPU's fold of a
  /// selection beside the engine's (this file's ↩️ of 2026-11-14).
  bool takesWhole(DirtyRegion pixels, {required bool anyByte}) {
    final box = this.box;
    if (box == null ||
        pixels.left < box.left ||
        pixels.top < box.top ||
        pixels.rightExclusive > box.left + box.width ||
        pixels.bottomExclusive > box.top + box.height) {
      return false;
    }
    final mask = maskFor(
      left: pixels.left,
      top: pixels.top,
      width: pixels.rightExclusive - pixels.left,
      height: pixels.bottomExclusive - pixels.top,
    );
    return _everyByteAtLeast(mask, anyByte ? 1 : 255);
  }

  /// Has what [maskFor] reads told with no wait for the GPU, where it can be
  /// ([CanvasSelectionRegion.askRunsAhead]): what will read it, and may wait
  /// for nothing then, says so as soon as it knows.
  void asksAhead() {}

  /// Whether [maskFor] answers with nothing asked of the GPU — what the
  /// engine made of this clip read here already, or never made there.
  bool get readsHere;

  /// How much of each pixel of the box `[left, left+width) × [top, top+height)`
  /// the selection takes, a byte each, row by row.
  Uint8List maskFor({
    required int left,
    required int top,
    required int width,
    required int height,
  });

  /// The bytes [maskFor] reads, over every pixel this clip can select, made
  /// on the engine the first time what reads a selection there asks — the
  /// live stroke (`BrushLiveStrokeRasterizer`), a stamp's landing
  /// (`materializeBrushDabSequenceOnBitmapSurface`) — and kept as long as
  /// this clip ([EngineSelectionMasks.keptFor]), or till a confirmed box
  /// lets go of the erase laid under it (`EngineStampPictures.letGo`), or
  /// till a landing laid again on the next engine that made it is laid
  /// ([EngineSelectionMasks.layingAgain]): asked again, it is made again.
  ///
  /// ⚠️Only for a clip that [mayCover] some pixel: one that can select none
  /// has no box to make it over.
  GpuMask maskOnEngine() => EngineSelectionMasks.keptFor(this, _madeOnEngine);

  GpuMask _madeOnEngine();
}

final class _OutlineClip extends SelectionClip {
  _OutlineClip(this._region) : box = _region.pixelBoxWithin(null);

  final CanvasSelectionRegion _region;

  @override
  final ({int left, int top, int width, int height})? box;

  @override
  bool mayCover(DirtyRegion pixels) =>
      box != null && _region.mayCover(pixels);

  @override
  GpuMask _madeOnEngine() => EngineSelectionMasks.of(
    _region.spelled,
    box: box!,
    grow: 0,
    feather: 0,
    antiAlias: false,
  );

  @override
  void asksAhead() => unawaited(_region.askRunsAhead());

  @override
  bool get readsHere => true;

  @override
  Uint8List maskFor({
    required int left,
    required int top,
    required int width,
    required int height,
  }) => _region.maskFor(left: left, top: top, width: width, height: height);
}

/// A clip whose mask is a byte a pixel over its [box] ([_overItsBox]), the
/// windows [maskFor] reads cut from it.
abstract final class _CutFromItsBox extends SelectionClip {
  /// The mask's bytes over the whole [box], row after row.
  Uint8List get _overItsBox;

  @override
  bool mayCover(DirtyRegion pixels) {
    final box = this.box;
    return box != null &&
        pixels.rightExclusive > box.left &&
        pixels.left < box.left + box.width &&
        pixels.bottomExclusive > box.top &&
        pixels.top < box.top + box.height;
  }

  @override
  Uint8List maskFor({
    required int left,
    required int top,
    required int width,
    required int height,
  }) {
    final mask = Uint8List(width * height);
    final box = this.box;
    if (box == null) {
      return mask;
    }
    final fromX = math.max(left, box.left);
    final toX = math.min(left + width, box.left + box.width);
    final fromY = math.max(top, box.top);
    final toY = math.min(top + height, box.top + box.height);
    if (toX <= fromX || toY <= fromY) {
      return mask;
    }
    final read = _overItsBox;
    for (var y = fromY; y < toY; y += 1) {
      final row = (y - top) * width;
      mask.setRange(
        row + fromX - left,
        row + toX - left,
        read,
        (y - box.top) * box.width + fromX - box.left,
      );
    }
    return mask;
  }
}

/// A selection read at its softness inside its wall: its mask made on the
/// engine over its whole box ([maskOnEngine]), and the windows [maskFor]
/// reads cut from that same mask read back.
///
/// ↩️Till 2026-11-14 the CPU made each window's bytes itself
/// (`buildSelectionMask`, reading the passes' reach around the window) — a
/// second maker of one selection, whose 8-bit fold could leave other bytes
/// than the engine's (board `a-selection-mask-is-built-on-the-cpu-at-every-move`,
/// L2d).
final class _ReadClip extends _CutFromItsBox {
  _ReadClip(
    this._region, {
    required PasteboardWall wall,
    required SelectionMaskOptions options,
  }) : _options = options,
       box = _region.pixelBoxWithin(wall.region, pad: options.bboxPad);

  final CanvasSelectionRegion _region;
  final SelectionMaskOptions _options;

  @override
  final ({int left, int top, int width, int height})? box;

  /// Over the whole reading's box: the windows [maskFor] reads are cut
  /// from it. On the engine it is passes the UI thread does not wait for,
  /// made once for the clip and let go of with it (2026-11-13 · 14) — where
  /// the CPU made a window's bytes and handed them up at every move.
  @override
  GpuMask _madeOnEngine() {
    final box = this.box;
    if (box == null) {
      throw StateError('a selection that meets no pixel of its wall');
    }
    return EngineSelectionMasks.of(
      _region.spelled,
      box: box,
      grow: _options.growPx,
      feather: _options.featherPx,
      antiAlias: _options.antiAlias,
    );
  }

  /// What [maskOnEngine] made, read back the first time a window is asked
  /// and kept with the clip. ⚠️KEPT: a clip does not change, and what asks
  /// windows walks a tile at a time — the grid off the engine's (a colour
  /// verb's Dart pass, a lift's Dart walk, an erase read as a picture),
  /// which the app does not take; read again a window each, a selection's
  /// inverse would be its wall read back a tile each.
  @override
  Uint8List get _overItsBox => _readBytes ??= maskOnEngine().read();
  Uint8List? _readBytes;

  @override
  bool get readsHere => _readBytes != null;
}

/// Every pixel of [box] ([SelectionClip.whole]): 255 over it, made on the
/// engine as a selection of that one rectangle — the one maker of a mask
/// there ([EngineSelectionMasks.of]), whose passes the UI thread does not
/// wait for —, and here with nothing to read.
final class _WholeClip extends _CutFromItsBox {
  _WholeClip(this.box);

  @override
  final ({int left, int top, int width, int height}) box;

  @override
  GpuMask _madeOnEngine() {
    final (:left, :top, :width, :height) = box;
    return EngineSelectionMasks.of(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(
          left: left.toDouble(),
          top: top.toDouble(),
          right: (left + width).toDouble(),
          bottom: (top + height).toDouble(),
        ),
      ).spelled,
      box: box,
      grow: 0,
      feather: 0,
      antiAlias: false,
    );
  }

  @override
  bool get readsHere => true;

  @override
  Uint8List get _overItsBox => _whole ??= Uint8List(box.width * box.height)
    ..fillRange(0, box.width * box.height, 255);
  Uint8List? _whole;
}

/// [_of] over [box] alone ([SelectionClip.window]): its mask the window of
/// [_of]'s on the engine, and here the window [_of] reads.
final class _WindowClip extends _CutFromItsBox {
  _WindowClip(this._of, this.box);

  final SelectionClip _of;

  @override
  final ({int left, int top, int width, int height}) box;

  @override
  GpuMask _madeOnEngine() =>
      EngineSelectionMasks.window(_of.maskOnEngine(), box: box);

  @override
  bool get readsHere => _of.readsHere;

  @override
  Uint8List get _overItsBox => _read ??= _of.maskFor(
    left: box.left,
    top: box.top,
    width: box.width,
    height: box.height,
  );
  Uint8List? _read;
}

/// What [_of] and [_with] both take over [box] ([SelectionClip.both]): a
/// byte a pixel, one's share of the other's.
///
/// ⚠️Its bytes are the CPU's, read back of a mask made on the engine once a
/// clip: the engine's own cut of a mask by another
/// ([EngineSelectionMasks.cut]) takes a pixel whole or not at all, and a
/// feathered selection is neither.
final class _BothClip extends _CutFromItsBox {
  _BothClip(this._of, this._with, this.box);

  final SelectionClip _of;
  final SelectionClip _with;

  @override
  final ({int left, int top, int width, int height}) box;

  @override
  GpuMask _madeOnEngine() =>
      EngineSelectionMasks.ofBytes(_overItsBox, box: box);

  @override
  bool get readsHere => _read != null || (_of.readsHere && _with.readsHere);

  Uint8List _bytesOf(SelectionClip clip) => clip.maskFor(
    left: box.left,
    top: box.top,
    width: box.width,
    height: box.height,
  );

  @override
  Uint8List get _overItsBox => _read ??= () {
    final (mine, other) = (_bytesOf(_of), _bytesOf(_with));
    final both = Uint8List(mine.length);
    for (var i = 0; i < both.length; i += 1) {
      both[i] = (mine[i] * other[i] + 127) ~/ 255;
    }
    return both;
  }();
  Uint8List? _read;
}

/// Whether every byte of [bytes] is at least [least] — 1 or 255 —, four at
/// a time where it can ([SelectionClip.takesWhole] reads a whole tile's
/// window of a mask).
bool _everyByteAtLeast(Uint8List bytes, int least) {
  assert(least == 1 || least == 255, 'a word is told only of these two');
  // No zero byte among the four: the classic test, with no carry out.
  bool fourAtLeast(int word) => least == 255
      ? word == 0xFFFFFFFF
      : (word - 0x01010101) & ~word & 0x80808080 == 0;
  final words = bytes.lengthInBytes ~/ 4;
  var at = 0;
  if (bytes.offsetInBytes % 4 == 0) {
    for (final word in bytes.buffer.asUint32List(bytes.offsetInBytes, words)) {
      if (!fourAtLeast(word)) {
        return false;
      }
    }
    at = words * 4;
  }
  for (; at < bytes.length; at += 1) {
    if (bytes[at] < least) {
      return false;
    }
  }
  return true;
}
