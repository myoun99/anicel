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

/// A row's picture through [effects], whole and in no blend: what is laid by
/// a strength and a blend that are not its own to wear — a clip's base's are
/// its group's, a layered file's the layer's it is kept in.
RowPaint paintedThrough(List<ResolvedLayerEffect> effects) => (
  opacity: 1,
  blendMode: LayerBlendMode.normal,
  effects: effects,
  tint: null,
);

/// Whether what [paint] lays on several pictures at once is what it lays on
/// each: they need not be one picture first.
bool paintsEachAlike(RowPaint paint) =>
    paint.opacity >= 1 && passesThrough(paint);

/// Whether several pictures laid by [paint] lie among the rows, each by its
/// own blend, as a pass-through folder's do — it lays nothing over them but
/// its strength, which mixes them with what lies below (`passedThrough`).
bool passesThrough(RowPaint paint) =>
    paint.blendMode == LayerBlendMode.normal &&
    paint.effects.isEmpty &&
    paint.tint == null;
