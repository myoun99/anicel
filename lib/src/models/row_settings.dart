import 'layer.dart';
import 'layer_effect.dart'
    show
        effectChainWithSharedShape,
        effectsWithRowsRenamed,
        sameEffectChainShape;
import 'layer_id.dart';
import 'layer_kind.dart';

/// What a row is set to that every row 겸용 with it is set to as well — what
/// shows of it, on the canvas, on the sheet or on the row — in the order the
/// rail has them. Its folds and its open lanes are the group's too, and are
/// how the rail stands rather than what the row is.
enum RowSetting {
  mark,
  timesheet,
  clip,
  blendMode,
  matte,
  opacity,
  layerColor,
  transformSwitch,
  transformBasis,

  /// Which effects it has, in what order, each switched on or off and read
  /// at what — their numbers are each row's own ([sameEffectChainShape]).
  effects;

  /// Whether [a] and [b] are set alike in it.
  ///
  /// A matte names a row of its own cut, so the rows of two cuts that have
  /// one never are.
  bool isSame(Layer a, Layer b) => switch (this) {
    mark => a.mark == b.mark,
    timesheet => a.onTimesheet == b.onTimesheet,
    clip => a.clipsToBelow == b.clipsToBelow,
    blendMode => a.blendMode == b.blendMode,
    matte => a.matte == b.matte,
    opacity => a.opacity == b.opacity,
    layerColor => a.layerColor == b.layerColor,
    transformSwitch => a.transformEnabled == b.transformEnabled,
    transformBasis => a.transformBasis == b.transformBasis,
    effects => sameEffectChainShape(a.effects, b.effects),
  };
}

/// What [a] and [b] are set to otherwise.
List<RowSetting> rowSettingsApart(Layer a, Layer b) => [
  for (final setting in RowSetting.values)
    if (!setting.isSame(a, b)) setting,
];

/// [row] set as [origin] is, the row it is linked to — the group's settings
/// are the origin's, as its pictures are, and as the fields the two CUTS
/// share are (🗣️유저 2026-12-17: 「원본 것으로 (그림처럼 원본 승리)」).
/// ↩️The folds and the twirls alone were (F-302, F-360): the label, the
/// blend, the opacity and the rest stayed apart until the next press of one
/// wrote them all.
///
/// Of the effects that is the chain's shape, and its values too of a kind
/// whose chain is what the row is ([LayerKind.mirrorsEffects]) — as a write
/// of them crosses (`CutCommandCoordinator.layerEffectsCommands`).
///
/// [there] is the row of [row]'s cut that a row of [origin]'s is linked to,
/// for what names other rows ([Layer.rowsRead]). A matte lent that reaches
/// none there leaves [row]'s as it was (`UpdateLayerMatteCommand`).
Layer rowSetAs(
  Layer origin, {
  required Layer row,
  required LayerId? Function(LayerId id) there,
}) {
  final chain = effectsWithRowsRenamed(origin.effects, there);
  final matte = origin.matte;
  final lent = matte == null ? null : there(matte.row);
  return row.copyWith(
    mark: origin.mark,
    onTimesheet: origin.onTimesheet,
    clipsToBelow: origin.clipsToBelow,
    blendMode: origin.blendMode,
    matte: matte == null
        ? null
        : lent == null
        ? row.matte
        : matte.copyWith(row: lent),
    opacity: origin.opacity,
    layerColor: origin.layerColor,
    transformEnabled: origin.transformEnabled,
    transformBasis: origin.transformBasis,
    effects: origin.kind.mirrorsEffects
        ? chain
        : effectChainWithSharedShape(chain, onto: row.effects),
  );
}
