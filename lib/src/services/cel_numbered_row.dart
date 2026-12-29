import '../models/canvas_size.dart';
import '../models/cel_number_letters.dart';
import '../models/composite_tree.dart';
import '../models/layer_blend_mode.dart';
import '../models/layer_effect.dart';
import 'cel_layers_laid.dart' show CelLaid;
import 'layer_pose_matrix.dart' show LayerPlacement;
import 'row_paint.dart';

/// A row's nodes in its tree, bottom to top, as its chain [paint] makes
/// them — 🚨THE ONE LOWERING OF A CEL NUMBER (I-65), for every tree that
/// holds rows.
///
/// A chain with no cel number is the row's leaf, painted with [paint]
/// ([rowOf]). A chain that holds one is the row's picture under the links
/// before the number and the number's letters over it
/// ([CompositeCelNumber]), the links after it on the two as one picture —
/// then the row's strength and blend on that, once. So a blur after the
/// number blurs the letters too, and one before it does not (유저 08-07:
/// 「체인 위치 고정 반대 — 블러 걸고 싶은 상황을 막는 제한」); a second
/// number is written over the first.
///
/// 🚨ONE PICTURE ONLY WHERE THE TWO DO NOT DISTRIBUTE — the folder's law
/// (`folderNeedsCompositeBuffer`): a GROUP for links after the number, a
/// strength below 1 or a blend other than normal, and for a row that clips
/// or is clipped to ([asOnePicture] — cut or cutting as one picture,
/// I-92); otherwise the letters lie over the row in their place, which is
/// the same picture. ↩️Always a group until 10-27: a stroke's every step
/// rasterised each numbered row's group again — 🔬beside 8 numbered rows,
/// a step reached the screen at p50 18.6ms against 6.8 with the numbers
/// off, and 5.8 with the groups in place (card
/// paint-walk-redoes-the-same-work-each-step, Windows, profile).
///
/// The letters write what [writingOf] says ([celNumberWriting]) — asked
/// only of a row that holds a number — and stand where the number's keys
/// put them on [paper] ([effectStandPose]) — unkeyed, where a row stands at
/// rest. Over a drawing it writes nothing on (null: an in-between, F-742)
/// the tree is the same with no letters in it: the links after the number
/// go on spreading in the space they do beside one, so a row's blur does
/// not change from one block to the next.
///
/// ⚠️The links after a number apply to their group, in the space a
/// folder's do: on a row that its transform turns or scales, a blur after
/// the number spreads as a folder's blur, not as the row's own.
///
/// An onion ghost's tint goes where the row's strength does: over the
/// letters and the links after the number too, once — a numbered ghost is
/// one picture under it, the tint's colour taken last as on any ghost.
/// 🗣️a-numbered-rows-ghost-resolves-its-chain-unsplit-Q1 a (유저
/// 2026-11-17): 「그린다 — 고스트도 화면 그대로」, its letters the drawing's
/// it ghosts. ↩️A ghost took its chain unsplit till then: the debug build
/// asserted, and no picture of its frame was made.
///
/// [cel] is what the row shows where that is more than one plain layer,
/// lying at [placement]: it passes through where it may ([CelLaid]), and is
/// otherwise the row's picture, for the chain to run on and the letters to
/// lie over. The letters lie by the row's own leaf ([rowOf]) either way,
/// which then stands nowhere else.
List<CompositeNode<P>> celNumberedRow<P>({
  required RowPaint paint,
  required P Function(RowPaint paint) rowOf,
  required CelNumberWriting? Function() writingOf,
  required CanvasSize paper,
  required bool asOnePicture,
  CelLaid<P>? cel,
  LayerPlacement? placement,
}) {
  if (cel != null && !asOnePicture && paintsEachAlike(paint)) {
    return cel.at(placement);
  }
  CompositeNode<P> pictured(RowPaint paint) =>
      cel?.asOne(paint, placement) ?? CompositeLeaf<P>(rowOf(paint));
  final effects = paint.effects;
  final numbers = [
    for (var index = 0; index < effects.length; index += 1)
      if (effects[index].kind.drawsItsOwnPicture) index,
  ];
  if (numbers.isEmpty) {
    return [pictured(paint)];
  }
  final writing = writingOf();
  final row = pictured((
    opacity: 1,
    blendMode: LayerBlendMode.normal,
    effects: List.unmodifiable(effects.sublist(0, numbers.first)),
    tint: null,
  ));
  final leaf = switch (row) {
    final CompositeLeaf<P> leaf => leaf,
    _ => CompositeLeaf<P>(rowOf(paintedPlain)),
  };
  var nodes = <CompositeNode<P>>[row];
  for (var each = 0; each < numbers.length; each += 1) {
    final last = each == numbers.length - 1;
    final at = numbers[each];
    final opacity = last ? paint.opacity : 1.0;
    final blendMode = last ? paint.blendMode : LayerBlendMode.normal;
    final tint = last ? paint.tint : null;
    final after = List<ResolvedLayerEffect>.unmodifiable(
      effects.sublist(at + 1, last ? effects.length : numbers[each + 1]),
    );
    nodes = [
      ...nodes,
      if (writing != null)
        CompositeCelNumber<P>(
          on: leaf,
          letters: celNumberLettersOf(
            effects[at],
            writing: writing,
            paper: paper,
          ),
        ),
    ];
    if (after.isNotEmpty ||
        opacity < 1 ||
        blendMode != LayerBlendMode.normal ||
        tint != null ||
        (last && asOnePicture)) {
      nodes = [
        CompositeGroup<P>(
          children: List.unmodifiable(nodes),
          opacity: opacity,
          blendMode: blendMode,
          effects: after,
          tint: tint,
        ),
      ];
    }
  }
  return List.unmodifiable(nodes);
}

/// What [number] — a resolved cel number — writes, as [writing] says: the
/// letters a row's tree lays, and the ones the canvas's box frames
/// (F-477).
CelNumberLetters celNumberLettersOf(
  ResolvedLayerEffect number, {
  required CelNumberWriting writing,
  required CanvasSize paper,
}) {
  final stand = effectStandPose(number.stand!, paper);
  return CelNumberLetters(
    text: writing.text,
    color: number.color('ink'),
    center: stand.center,
    scale: stand.scale,
    ring: writing.ring,
    holdIn: writing.holdIn,
  );
}
