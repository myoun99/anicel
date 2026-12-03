import 'dart:convert';
import 'dart:typed_data';

import 'canvas_point.dart';
import 'dirty_region.dart';

/// A lifted RGBA pixel rectangle a dab can stamp 1:1 onto the canvas —
/// the engine primitive behind selection MOVE's bitmap lift (R14-④):
/// the pixels inside a selection are cut out of their cel with an erase
/// mask dab and land at the destination as a stamp dab, both through the
/// ordinary stroke funnel (undo and serialization come free).
///
/// Unlike [BrushTipMask] (square, alpha-only, resampled to the dab size),
/// a stamp is an arbitrary width×height straight-alpha RGBA image drawn
/// WITHOUT resampling — [landingRect] says where.
///
/// Immutable; committed dabs reference the stamp object directly.
class BrushStampImage {
  /// [rgba] is the stamp's from here, kept as it is given: whoever made
  /// the bytes writes them no more — every maker hands over bytes made for
  /// the stamp, and a stamp is immutable.
  ///
  /// 🔬Card whole-canvas-pixel-verbs-are-slow-on-a-5000-canvas, 2026-12-04,
  /// the desktop's VM: a 5000² 픽셀 복사 copied the 100 MB it had just read
  /// back (63 ms of its step), and held the two for as long as the stamp
  /// read lived — 유저 「최대한 사본안만드는게 중요」. ↩️Copied
  /// (`Uint8List.fromList`) from the first lift (R14-4, 2026-07-13) till
  /// then, at no one's word.
  BrushStampImage({
    required this.id,
    required this.width,
    required this.height,
    required Uint8List rgba,
  }) : _read = null {
    _checkNamedAndSized();
    _rgba = _checked(rgba);
  }

  /// A stamp whose bytes are held elsewhere and [rgba] reads the first time
  /// anything asks for them: the engine's picture of a stamp carried through
  /// a placement (`EngineStampPictures.carried`), which lands without them
  /// ever being read.
  BrushStampImage.read({
    required this.id,
    required this.width,
    required this.height,
    required Uint8List Function() rgba,
  }) : _read = rgba {
    _checkNamedAndSized();
  }

  void _checkNamedAndSized() {
    if (id.isEmpty) {
      throw ArgumentError.value(
        id,
        'id',
        'BrushStampImage.id must not be empty.',
      );
    }
    if (width <= 0 || height <= 0) {
      throw ArgumentError.value(
        width <= 0 ? width : height,
        width <= 0 ? 'width' : 'height',
        'BrushStampImage dimensions must be greater than 0.',
      );
    }
  }

  Uint8List _checked(Uint8List rgba) {
    if (rgba.length != width * height * 4) {
      throw ArgumentError.value(
        rgba.length,
        'rgba',
        'BrushStampImage.rgba must hold width * height * 4 bytes.',
      );
    }
    return rgba;
  }

  /// Stable identifier (e.g. `lift-<timestamp>`).
  final String id;

  final int width;
  final int height;

  /// Row-major straight-alpha RGBA bytes.
  Uint8List get rgba => _rgba ??= _checked(_read!());
  final Uint8List Function()? _read;
  Uint8List? _rgba;

  /// How many of its bytes are held here now: none of a stamp whose
  /// bytes are held elsewhere ([BrushStampImage.read]) till something
  /// has asked for them ([rgba]). Asking this reads nothing — what a
  /// census counts a stamp by (F-627, 2026-12-01).
  int get bytesHere => _rgba == null ? 0 : width * height * 4;

  /// Where this stamp lands for a dab centred at [center]: the stamp's
  /// straight-alpha pixels land 1:1 source-over centered on the dab
  /// (integer top-left from the center, so a lift-then-drop round trip is
  /// byte-exact at full opacity). Pixel (u, v) lands exactly on canvas
  /// pixel (left + u, top + v) where left/top derive from the dab center —
  /// a lift-then-drop round trip is byte-exact.
  ///
  /// 🚨ONE arithmetic for the commit's stamp blend, the fill preview, the
  /// float hold and the landed-ink painter (round 8 of the audit,
  /// 2026-09-06) — the float hold's comment used to say "by the same
  /// arithmetic the stamp blend uses", which is a clone confessing.
  /// Pasteboard coordinates are negative and land the same way; the clip
  /// against a wall is the CALLER's decision (pasteboard for the commit,
  /// canvas for the fill's settling bounds), not this rect's.
  ///
  /// 🚨A half lands right and down, wherever it is (브러시/렌더링
  /// 2026-12-01 03:16, H108): `round()` sent a half AWAY from zero, so a
  /// corner at -0.5 landed at -1 and one at 0.5 at 1 — two stamps a pixel
  /// apart moved by a typed half landed two apart across zero, which
  /// splits a picture once each of its floats keeps only its own ink. A
  /// move now lands every stamp the same whole pixels on. ⛔Not
  /// `(x + 0.5).floor()`: the sum rounds before the floor, and
  /// 0.49999999999999994 + 0.5 is 1.
  DirtyRegion landingRect(CanvasPoint center) {
    final left = _halfUp(center.x - width / 2);
    final top = _halfUp(center.y - height / 2);
    return DirtyRegion(
      left: left,
      top: top,
      rightExclusive: left + width,
      bottomExclusive: top + height,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'width': width,
    'height': height,
    'rgba': base64Encode(rgba),
  };

  factory BrushStampImage.fromJson(Map<String, dynamic> json) {
    return BrushStampImage(
      id: json['id'] as String,
      width: json['width'] as int,
      height: json['height'] as int,
      rgba: base64Decode(json['rgba'] as String),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! BrushStampImage ||
        other.id != id ||
        other.width != width ||
        other.height != height) {
      return false;
    }
    for (var index = 0; index < rgba.length; index += 1) {
      if (other.rgba[index] != rgba[index]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(id, width, height, width * height * 4);

  @override
  String toString() =>
      'BrushStampImage(id: $id, width: $width, height: $height)';
}

/// [x] to the nearest whole, a half up ([BrushStampImage.landingRect]).
int _halfUp(double x) {
  final whole = x.floor();
  return x - whole >= 0.5 ? whole + 1 : whole;
}
