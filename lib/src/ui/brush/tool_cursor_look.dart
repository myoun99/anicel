import 'dart:typed_data' show ByteData;
import 'dart:ui' as ui show PictureRecorder;

import 'package:flutter/material.dart';

import '../../models/app_input_settings.dart' show CursorHand;
import '../canvas/raster_picture.dart' show withPicture;
import '../repaint_props.dart';
import 'tool_glyph.dart';

/// One tool cursor's LOOK: the painter that draws it, the box it draws in,
/// and where in that box the pointer's own point is.
///
/// The sprite that wears it (`tool_cursor_sprite.dart`) records the look
/// once and MOVES it: a look is what stays the same between two pointer
/// positions. The painter is the one description of the pixels — the
/// sprite draws no line of its own.
///
/// [key] is the look's identity BY VALUE: two looks with equal keys have
/// equal pixels.
class ToolCursorLook {
  const ToolCursorLook({
    required this.key,
    required this.painter,
    required this.extent,
    required this.hotspot,
  });

  final Object key;

  /// Paints the whole look into a box of [extent], at the box's origin.
  final CustomPainter painter;

  /// The box the look is painted in, logical pixels.
  final Size extent;

  /// Where in the box the pointer's point sits — the ring's centre, the
  /// drop under the bucket, the dropper's tip.
  final Offset hotspot;

  /// The look at [scale], [width] by [height] pixels of it from its box's
  /// corner — premultiplied RGBA, as a system's cursor and the compositor are
  /// handed a picture. Null where the engine reads none back.
  Future<ByteData?> pixels({
    required int width,
    required int height,
    required double scale,
  }) async {
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder)..scale(scale), extent);
    final image = await withPicture(
      recorder,
      (picture) => picture.toImage(width, height),
    );
    try {
      return await image.toByteData();
    } finally {
      image.dispose();
    }
  }

  /// This look of a tool held in [hand] — mirrored about the box's middle,
  /// its point with it, for the hand that mirrors ([CursorHand.mirrors]);
  /// this very look for the other. The system's cursor and the sprite wear
  /// what it answers alike, as the tool's button wears its glyph
  /// ([HeldToolGlyph]) — I-192.
  ///
  /// ⛔Not the tip's outline nor the crosshair: the outline is the stroke
  /// the brush will lay, and the crosshair holds no tool.
  ToolCursorLook heldBy(CursorHand hand) => hand.mirrors
      ? ToolCursorLook(
          key: '$key-${hand.name}',
          painter: _MirroredLookPainter(painter),
          extent: extent,
          hotspot: Offset(extent.width - hotspot.dx, hotspot.dy),
        )
      : this;
}

/// [look] mirrored about its box's middle ([ToolCursorLook.heldBy]) —
/// repainted when it is: a look that follows the aim (the eyedropper's
/// swatch) tells its sprite through its own `repaint`.
class _MirroredLookPainter extends CustomPainter with RepaintOnProps {
  const _MirroredLookPainter(this.look);

  final CustomPainter look;

  @override
  void addListener(VoidCallback listener) => look.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => look.removeListener(listener);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(size.width, 0)
      ..scale(-1, 1);
    look.paint(canvas, size);
    canvas.restore();
  }

  @override
  Object get props => look;
}

/// R26 #22 / #23: a tool ICON as the cursor — the glyph in black under the
/// same glyph in white one pixel up-left, so it reads over ink and paper
/// alike. Exactly what the `Icon` pair drew before F-130 made the look a
/// painter the sprite can move without a rebuild.
class ToolIconCursorPainter extends CustomPainter with RepaintOnProps {
  const ToolIconCursorPainter({required this.icon});

  final IconData icon;

  /// The box: the larger glyph's size.
  static const double boxSide = 22;

  @override
  void paint(Canvas canvas, Size size) {
    _glyph(canvas, 22, const Color(0x8C000000), Offset.zero);
    _glyph(canvas, 20, const Color(0xFFFFFFFF), const Offset(1, 1));
  }

  /// One glyph, centred in a square of [side] the way `Icon` centres its
  /// own: unit line height, even leading.
  void _glyph(Canvas canvas, double side, Color color, Offset at) {
    final painter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          inherit: false,
          color: color,
          fontSize: side,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontFamilyFallback: icon.fontFamilyFallback,
          height: 1.0,
          leadingDistribution: TextLeadingDistribution.even,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      at + Offset((side - painter.width) / 2, (side - painter.height) / 2),
    );
    painter.dispose();
  }

  @override
  Object get props => icon;
}

/// R26 #23: the fill tool wears the bucket ([BucketCursorPainter]); the
/// foot of its drop is the hot spot.
ToolCursorLook fillCursorLook() => const ToolCursorLook(
  key: 'fill',
  painter: BucketCursorPainter(),
  extent: Size(ToolIconCursorPainter.boxSide, ToolIconCursorPainter.boxSide),
  hotspot: Offset(4.5, 19),
);

/// The fill TOOL's glyph ([FillGlyph.tool]) as the cursor: the icon
/// cursor's two inks, in the pose the rail's fill button wears too.
class BucketCursorPainter extends CustomPainter with RepaintOnProps {
  const BucketCursorPainter();

  static const ToolIconCursorPainter _bucket = ToolIconCursorPainter(
    icon: FillGlyph.icon,
  );

  @override
  void paint(Canvas canvas, Size size) {
    const glyph = FillGlyph.tool;
    canvas
      ..save()
      ..transform(glyph.turnIn(size.width).storage);
    if (glyph.keptTo(size.width) case final kept?) {
      canvas.clipRect(Rect.fromLTRB(0, -size.height, size.width, kept));
    }
    _bucket.paint(canvas, size);
    canvas.restore();
  }

  @override
  Object get props => _bucket.props;
}

/// I-54: the pen the drawing tools wear when the user chose it — 「펜 모양
/// 아이콘」, one size; its point is the hot spot. The system wears it as its
/// cursor (`lookSystemCursor`); the app draws it, a sprite, for a pointer
/// the system shows none (`appDrawsDrawingCursor`).
ToolCursorLook penCursorLook() => const ToolCursorLook(
  key: 'pen',
  painter: ToolIconCursorPainter(icon: Icons.edit),
  extent: Size(ToolIconCursorPainter.boxSide, ToolIconCursorPainter.boxSide),
  hotspot: Offset(3, 19),
);

/// R26 #22: the eyedropper wears its own icon; its tip is the hot spot, so
/// the glyph hangs up-left of the point being sampled.
ToolCursorLook eyedropperCursorLook() => const ToolCursorLook(
  key: 'eyedropper',
  painter: ToolIconCursorPainter(icon: Icons.colorize),
  extent: Size(ToolIconCursorPainter.boxSide, ToolIconCursorPainter.boxSide),
  hotspot: Offset(3, 21),
);
