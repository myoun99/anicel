import '../models/layer_blend_mode.dart';
import '../models/layer_effect.dart';

/// How a row composites, apart from its pixels and where it lies: its
/// strength, its blend and its effect chain — and an onion ghost's tint,
/// taken last over what the three make (`onionTintColorMatrix`); null for
/// every row but a ghost.
typedef RowPaint = ({
  double opacity,
  LayerBlendMode blendMode,
  List<ResolvedLayerEffect> effects,
  int? tint,
});

/// A row's picture as it is: whole, in no blend, through nothing.
const RowPaint paintedPlain = (
  opacity: 1,
  blendMode: LayerBlendMode.normal,
  effects: [],
  tint: null,
);

/// Whether what [paint] lays on several pictures at once is what it lays on
/// each: they need not be one picture first.
bool paintsEachAlike(RowPaint paint) =>
    paint.opacity >= 1 &&
    paint.blendMode == LayerBlendMode.normal &&
    paint.effects.isEmpty &&
    paint.tint == null;
