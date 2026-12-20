import 'attached_layer_resolve.dart'
    show attachedLayersOf, isSyncedAttachedLayer;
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
/// one of them, and its kind is its own — not its base's, which a synced
/// attach row and a row of the conte wear ([ridersTurningWith]).
///
/// 🗣️I-229 (유저 2026-12-20): 「프리 어태치 레이어는 레이어 아이콘 눌러서
/// 레이어타입 변경가능하게」. ↩️No attach row turned: a free one wore its
/// base's kind too.
bool turnsBetweenKinds(Layer layer) =>
    layerKindChoices.contains(layer.kind) &&
    !isSyncedAttachedLayer(layer) &&
    !_wearsTheConte(layer);

/// Whether [layer] is a conte row riding another: a cut holds one conte
/// ([cutAcceptsAnotherStoryboardLayer]), so the kind is its base's.
bool _wearsTheConte(Layer layer) =>
    isAttachedLayer(layer) && layer.kind == LayerKind.storyboard;

/// Whether [layer], standing in [cut], can turn into [kind] — by the rules
/// the kinds already keep (「규칙은 다른거 참고해서」): a cut's ONE conte
/// ([cutAcceptsAnotherStoryboardLayer]), and an image holding one cel
/// ([layerKindHolds] — 「셀이 여럿인 곳은 그 차이를 보여 주되 고를
/// 수 없다」), the base's and each of [ridersTurningWith]'s. The kind it is
/// now it can always stay.
///
/// ⛔An attach row is no conte (🗣️I-229: 「물론 단독으로 콘티행으로는
/// 변경불가」): it is one where its base is.
bool canTurnInto(Layer layer, LayerKind kind, {required Cut cut}) {
  if (!turnsBetweenKinds(layer) || !layerKindChoices.contains(kind)) {
    return false;
  }
  if (kind == layer.kind) {
    return true;
  }
  return switch (kind) {
    LayerKind.storyboard =>
      !isAttachedLayer(layer) && cutAcceptsAnotherStoryboardLayer(cut),
    LayerKind.image => [layer, ...ridersTurningWith(layer, kind, cut)].every(
      (row) => layerKindHolds(
        LayerKind.image,
        laneBlockStarts(row.timeline).length,
      ),
    ),
    _ => true,
  };
}

/// The rows that turn with [layer] in [cut] as it turns into [kind]: its
/// attach rows of a kind the type button turns between ([layerKindChoices])
/// that wear the base's — a synced one always, as it wears the base's
/// timing; a free one where the base turns into the conte, whose rows are
/// all timed by its law (F-650), or out of it.
///
/// 🗣️F-708 (유저 2026-12-14): 「레이어에서 기준행 도중에 이미지에서
/// 애니메이션으로 바꾸면 싱크행의 아이콘이 안따라감」. ↩️The base turned
/// alone, and its riders kept the kind they were born with.
///
/// ↩️A free row turned with its base between the image and the animation
/// too, until its own button turned it (I-229): one of two cels held its
/// base back from the image.
///
/// ⚠️A direction row mounted on a base keeps its own: a kind does not
/// cross into or out of the instruction rows
/// (`CutCommandCoordinator.updateLayerKind`).
List<Layer> ridersTurningWith(Layer layer, LayerKind kind, Cut cut) => [
  for (final rider in attachedLayersOf(layer.id, cut.layers))
    if (layerKindChoices.contains(rider.kind) &&
        (isSyncedAttachedLayer(rider) ||
            layer.kind == LayerKind.storyboard ||
            kind == LayerKind.storyboard))
      rider,
];
