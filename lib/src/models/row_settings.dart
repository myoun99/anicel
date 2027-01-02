import 'layer.dart';
import 'layer_effect.dart'
    show
        effectChainWithSharedShape,
        effectsWithRowsRenamed,
        sameEffectChainShape;
import 'layer_id.dart';
import 'layer_kind.dart';
import 'media_reference.dart';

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

  /// The file its cels are made of ([MediaReference.file]), or that they are
  /// of none — where each row stands its picture is its own.
  file,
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
    file => a.mediaReference?.file == b.mediaReference?.file,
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
///
/// 🗣️F-374-Q10 (유저 2026-10-17: 「같은 셀을 보는 쓰임을 전부 같이」): the
/// file is the group's, as the cels are ([ReferenceFile]). ↩️Each kept its
/// own, or none, over the origin's cels (1.0.1 too, 2027-01-02): a movie's
/// row made one with a drawn one showed nothing there, its cel holding no
/// picture of its own.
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
    mediaReference: _shownAs(origin.mediaReference, own: row.mediaReference),
    transformEnabled: origin.transformEnabled,
    transformBasis: origin.transformBasis,
    effects: origin.kind.mirrorsEffects
        ? chain
        : effectChainWithSharedShape(chain, onto: row.effects),
  );
}

/// What a row that showed its [own] file shows of [origin]'s: the file, from
/// where the cels have it laid, standing where its own stood — or as the
/// origin's does, where it had none.
MediaReference? _shownAs(MediaReference? origin, {MediaReference? own}) =>
    origin == null || own == null
    ? origin
    : own.showing(origin.file).copyWith(laid: origin.laid);
