import 'cel_bank_lanes.dart' show laneBlockStarts;
import 'conte_group.dart' show cutAcceptsAnotherStoryboardLayer;
import 'cut.dart';
import 'layer.dart';
import 'layer_kind.dart';

/// Whether a row of [cels] cels can be [kind]: an image layer holds ONE cel
/// a cut by definition ([LayerKind.holdsSingleCel]) — or none yet, as an
/// image row may (F-98: 「이미지 레이어도 프레임이 없는 상태는 존재함」).
///
/// 🗣️F-613-Q1 (유저 2026-11-19): 「허용 — 빈 이미지 행이 된다」, of an
/// empty row turned from its type button. ↩️Exactly one: the import that
/// wrote this never met a row of none.
bool layerKindHolds(LayerKind kind, int cels) =>
    !kind.holdsSingleCel || cels <= 1;

/// [picked], for a layer of [cels] cels where it holds that many
/// ([layerKindHolds]) — an animation where it does not.
///
/// ⛔ONE answer for those that ask it: the import window's one-picture row
/// and the media pool's preset (asset-placement-presets Q4) — each spelled
/// it until the third came. ↩️A cut folder's row was the third, until a
/// folder came in as its files (H93).
LayerKind layerKindHolding(LayerKind picked, int cels) =>
    layerKindHolds(picked, cels) ? picked : LayerKind.animation;

/// The kinds a row's TYPE BUTTON turns it between — the picture rows of
/// the action section (🗣️F-613, 유저 2026-11-19: 「레이어영역의 레이어의
/// 아이콘 누르면 변경가능한 대상 뜨고 변경가능하게. 우선 액션란의
/// 이미지-애니메이션-콘티 이 세가지 타입 변경가능하게」).
const layerKindChoices = [
  LayerKind.image,
  LayerKind.animation,
  LayerKind.storyboard,
];

/// Whether [layer]'s type button turns it between [layerKindChoices]: it is
/// one of them, and not an attach row, which wears its base's kind.
bool turnsBetweenKinds(Layer layer) =>
    layerKindChoices.contains(layer.kind) && !isAttachedLayer(layer);

/// Whether [layer], standing in [cut], can turn into [kind] — by the rules
/// the kinds already keep (「규칙은 다른거 참고해서」): a cut's ONE conte
/// ([cutAcceptsAnotherStoryboardLayer]), and an image holding one cel
/// ([layerKindHolds] — 「셀이 여럿인 곳은 그 차이를 보여 주되 고를
/// 수 없다」). The kind it is now it can always stay.
bool canTurnInto(Layer layer, LayerKind kind, {required Cut cut}) {
  if (!turnsBetweenKinds(layer) || !layerKindChoices.contains(kind)) {
    return false;
  }
  if (kind == layer.kind) {
    return true;
  }
  return switch (kind) {
    LayerKind.storyboard => cutAcceptsAnotherStoryboardLayer(cut),
    LayerKind.image => layerKindHolds(
      LayerKind.image,
      laneBlockStarts(layer.timeline).length,
    ),
    _ => true,
  };
}
