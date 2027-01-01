import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/rendering.dart' show Matrix4, MatrixUtils;

import '../../core/argb_channels.dart';
import '../../models/bitmap_surface.dart';
import '../../models/canvas_point.dart';
import '../../models/cel_photo.dart';
import '../../models/guide_transform.dart';
import '../../services/canvas_color_sampler.dart' show surfacePixelRgba;
import '../../services/canvas_read_source.dart';
import '../export/offscreen_raster.dart' show rasterizeOffscreen;
import 'sheet_reads.dart';
import 'sheet_windows.dart';

/// THE COLOURS AN EYEDROPPER TAKES OFF A SHEET.
///
/// 🗣️유저 2026-12-30 (sheets-ink-takes-the-canvas-tools-Q3): 「스포이트는
/// 설정대로 표시/레이어에 맞춰서. 표시는 말한대로 보이는색그대로, 레이어는
/// 잉크만」. In a picture it is the canvas's own there
/// ([SheetReads.colourOnPicture]).
///
/// What a paper prints is drawn once for the eyedropper that comes over it
/// and read here from then on ([coming] is it on its way), till the paper
/// prints anything else; the ink over it is read as it stands.
final class SheetColours {
  /// Longer than this no side of a paper is drawn to be read, and no finer
  /// than two pixels to a unit.
  static const double _longestSide = 4096;
  static const double _finest = 2;

  _Print? _print;
  _Printed? _asked;
  Future<void>? _coming;

  /// The paper asked for last on its way — null once it is read.
  Future<void>? get coming => _coming;

  /// The opaque colour at [at] on the paper, read by [source] — null where
  /// there is none to take, or none yet ([coming]).
  int? at(
    ui.Offset at, {
    required CanvasReadSource source,
    required SheetReads reads,
    required SheetCels cels,
  }) {
    final owner = sheetInkOwnerAt(cels.windows, at);
    if (owner is SheetPictureWindow) {
      final back = Matrix4.tryInvert(owner.canvasToPaper);
      final there = back == null ? null : MatrixUtils.transformPoint(back, at);
      return there == null
          ? null
          : reads.colourOnPicture(
              owner,
              CanvasPoint(x: there.dx, y: there.dy),
              source,
            );
    }
    final ink = owner is SheetInkWindow
        ? _inkAt(owner, cels.celOf(owner), at)
        : 0;
    if (source == CanvasReadSource.layer) {
      return ink & 0xFF == 0 ? null : _over(_white, ink);
    }
    final paper = reads
        .papers()
        .where((shown) => shown.paper.contains(at))
        .firstOrNull;
    if (paper == null) {
      return null;
    }
    final under = _printOf(
      _Printed(paper, sheetPhotosOn(paper.paper, cels)),
    )?.at(at);
    return under == null ? null : _over(under, ink);
  }

  static int _inkAt(SheetInkWindow window, BitmapSurface cel, ui.Offset at) {
    final pixel = window.placement.pixelOf(at);
    return surfacePixelRgba(cel, pixel.dx.floor(), pixel.dy.floor()) ?? 0;
  }

  static const int _white = 0xFFFFFFFF;

  /// [ink], straight RGBA, over [under], opaque ARGB.
  static int _over(int under, int ink) {
    final alpha = (ink & 0xFF) / 255;
    int mixed(int below, int above) =>
        (above * alpha + below * (1 - alpha)).round();
    return _opaque(
      mixed(argbRed(under), (ink >> 24) & 0xFF),
      mixed(argbGreen(under), (ink >> 16) & 0xFF),
      mixed(argbBlue(under), (ink >> 8) & 0xFF),
    );
  }

  _Print? _printOf(_Printed wanted) {
    if (_print case final print? when print.of.isAs(wanted)) {
      return print;
    }
    if (_asked?.isAs(wanted) ?? false) {
      return null;
    }
    _asked = wanted;
    final coming = _drawn(wanted).then((print) {
      if (identical(_asked, wanted)) {
        _asked = null;
        _coming = null;
        _print = print;
      }
    });
    _coming = coming;
    return null;
  }

  static Future<_Print> _drawn(_Printed wanted) async {
    final paper = wanted.paper.paper;
    final scale = math.min(_finest, _longestSide / paper.longestSide);
    final image = await rasterizeOffscreen(
      width: (paper.width * scale).ceil(),
      height: (paper.height * scale).ceil(),
      paint: (canvas) => paintSheetUnderItsInk(
        canvas,
        wanted.paper,
        onto: GuideTransform(
          scale,
          0,
          0,
          scale,
          -paper.left * scale,
          -paper.top * scale,
        ),
        photos: wanted.photos,
      ),
    );
    try {
      final bytes = await image.toByteData();
      return _Print(
        wanted,
        scale,
        image.width,
        image.height,
        Uint8List.sublistView(bytes!),
      );
    } finally {
      image.dispose();
    }
  }

  /// Forgets what was drawn: an image a paper prints landed, or no
  /// eyedropper is over the sheet any more.
  void forget() {
    _print = null;
    _asked = null;
    _coming = null;
  }
}

int _opaque(int red, int green, int blue) =>
    0xFF000000 | red << 16 | green << 8 | blue;

/// What a drawn paper shows.
///
/// 🚨AN OBJECT: two askings that show the same are two — [SheetColours.forget]
/// between them says so —, and only the last one's answer is kept. ↩️It was a
/// record, whose identity no compiled build answers for: the release kept no
/// paper at all (저장 2027-01-02).
final class _Printed {
  const _Printed(this.paper, this.photos);

  final SheetPaperShown paper;
  final SheetPhotosLaid photos;

  /// Whether [other] shows the same.
  bool isAs(_Printed other) =>
      paper.paper == other.paper.paper &&
      paper.of == other.paper.of &&
      mapEquals(_photosById, other._photosById);

  Map<String, List<CelPhoto>> get _photosById => {
    for (final MapEntry(:key, :value) in photos.of.entries) key.id: value,
  };
}

/// A paper drawn: its pixels, premultiplied RGBA, [scale] of them to a unit.
final class _Print {
  const _Print(this.of, this.scale, this.width, this.height, this.bytes);

  final _Printed of;
  final double scale;
  final int width;
  final int height;
  final Uint8List bytes;

  /// The opaque colour printed at [at], on white where it is printed thin —
  /// null where nothing is.
  int? at(ui.Offset at) {
    final from = (at - of.paper.paper.topLeft) * scale;
    final x = from.dx.floor().clamp(0, width - 1);
    final y = from.dy.floor().clamp(0, height - 1);
    final pixel = (y * width + x) * 4;
    final alpha = bytes[pixel + 3];
    if (alpha == 0) {
      return null;
    }
    int onWhite(int channel) => bytes[pixel + channel] + 255 - alpha;
    return _opaque(onWhite(0), onWhite(1), onWhite(2));
  }
}
