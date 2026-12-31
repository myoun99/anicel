import '../core/frozen_collections.dart';
import 'cut.dart';
import 'layer.dart';
import 'layer_folder.dart' show attachGroupBaseOf;
import 'layer_id.dart';
import 'layer_kind.dart';
import 'storyboard_coverage.dart';

/// A CUT'S CONTE GROUP, AND THE SEATS IN IT (I-73).
///
/// A cut's conte is a GROUP: its BASE — the cut's storyboard row that rides
/// no other — and the attach rows riding it, above and below, with the 공정
/// folders filing them. The storyboard panel lays every cut's group out as
/// one set of rows on the track's axis, and each of those rows wears ONE
/// head for all the cuts
/// (유저 2026-10-08: 「콘티레이어 권고한대로 머리만 한벌 ok. 맘에드는
/// 생각이야. 겸용컷이랑 같은 느낌이네」 · 「이거만 눈이랑 불투명도조차
/// 링크하도록. 그거마저 머리로서 하나로되도록 통일」).
///
/// So a row of the group needs a name that is the same in every cut, and
/// no layer id is one — each cut keeps its own layers. That name is its
/// row of the TRACK'S CONTE STRUCTURE ([Layer.conteKey], F-343), which
/// lays every cut's conte alike — so the rail reads the rows by their
/// SEAT: 0 for the base, +k for the k-th member above it and −k for
/// the k-th below, counted from the base outward in the cut's stack.

/// Whether [layer] is a cut's conte BASE: a storyboard row that rides no
/// other.
///
/// 🚨NOT 「a storyboard row」. An attach row made from the conte row is a
/// storyboard row too — it takes its base's kind
/// (`FoldersAndAttachments.addAttachedLayer`) — and one attached BELOW sits
/// before its base in the cut's list. Measured 2026-10-08: after 「어태치
/// 추가 — 아래」 on a conte row, 「the first storyboard row」 named the
/// attach row, and everything that asks for the cut's conte — the strip,
/// the conte sheet, the trims — followed it there.
bool isConteBase(Layer layer) =>
    layer.kind == LayerKind.storyboard && !isAttachedLayer(layer);

/// Whether [layer] rides the CONTE of [stack] — a row of its conte group
/// other than the conte itself.
///
/// 🗣️I-73-one-head-Q1 (유저 2026-10-09 → `refuse`): 「콘티의 어태치 행은
/// 떼지 못하게 한다」. Such a row is never let go — neither by the menu's
/// 어태치 해제 nor by dragging it out of its group: an attach row takes its
/// base's kind, so a let-go one would be a second conte in its cut, and the
/// same seat of the track's other cuts would keep theirs.
bool ridesTheConte(Layer layer, Iterable<Layer> stack) {
  final baseId = layer.attachedToLayerId;
  if (baseId == null) {
    return false;
  }
  for (final other in stack) {
    if (other.id == baseId) {
      return isConteBase(other);
    }
  }
  return false;
}

/// The cut's storyboard row — its conte BASE ([isConteBase]) — or null
/// when it has none.
///
/// A cut may hold at most ONE (the conte has one strip per cut, and the
/// coverage rule has one row to tile it). The verbs that could make a
/// second refuse — see [cutAcceptsAnotherStoryboardLayer] — but this does
/// NOT throw when it finds one anyway: it is read from painters and row
/// builds, and a throw there took the whole frame down with a red screen
/// (user, 2026-07-28). A file written by an older build, or a path nobody
/// guarded yet, must degrade to "the first one is the row" rather than to
/// no editor at all. [storyboardLayersOfCut] is how a caller that wants to
/// SAY something about the duplicate finds it.
///
/// The base of the cut's group, read once a cut ([conteGroupOf]). ↩️It
/// walked the cut's rows for it at every ask, and a step of a drag on the
/// storyboard asked it of every cut of the film some ten times over
/// (a-storyboard-drag-asks-every-cut-at-every-step, 2026-12-28).
Layer? storyboardLayerForCut(Cut cut) => conteRowAtSeat(cut, 0);

/// The frames [cut]'s conte tiles: from where it starts (after the のりしろ
/// an O.L leaves in front, F-227) for as long as the cut is. A row riding it
/// lives inside them (F-650).
ConteFrames conteFramesOf(Cut cut) {
  final start = storyboardConteStart(storyboardLayerForCut(cut)?.timeline);
  return (start: start, endExclusive: start + cut.duration);
}

/// [cut]'s PANELS under the coverage rule ([storyboardCoverageCells]), in its
/// conte's frames — one over the whole cut where it holds no conte.
///
/// ONE READING PER CUT, as its group is ([conteGroupOf]): the conte sheet,
/// the conte row's edges, the words row and the cut blocks each ask it of
/// every cut of a film, at every write.
List<StoryboardCoverageCell> contePanelsOf(Cut cut) =>
    _contePanels[cut] ??= frozenList(
      storyboardCoverageCells(
        timeline: storyboardLayerForCut(cut)?.timeline,
        cutDuration: cut.duration,
      ),
    );

final Expando<List<StoryboardCoverageCell>> _contePanels = Expando(
  'conte panels',
);

/// Whether [cut] holds a conte: a base ([storyboardLayerForCut]) with a
/// panel on it ([rowHoldsABlock]).
///
/// 🗣️H76 (유저 2026-11-24: 「콘티에서 콘티레이어 삭제하면 콘티행 +버튼말고
/// 그냥 빈공간되는데 로직 그냥 콘티레이어가 없으면 +버튼이도록 구조적으로
/// 심플하게 설정」; -Q1 11-25: it was 「콘티 블록(패널)을 전부 골라
/// 지웠다」). A base whose panels are all deleted stays, as a picture row
/// emptied does (F-98) — and is no conte to the eye, so the ONE answer the
/// ＋ is drawn, pressed and filled by is this, never whether the row is
/// there. ↩️The ＋ asked for the row, so an emptied one showed bare ground.
///
/// ONE READING PER CUT, as its panels are ([contePanelsOf]): the conte row's
/// cells, its ＋ and the words row's plates each ask it of every cut of a
/// film, at every step of a drag that lays the cuts.
bool cutHoldsConte(Cut cut) => _holdsConte[cut] ??= switch (
  storyboardLayerForCut(cut)
) {
  final base? => rowHoldsABlock(base),
  null => false,
};

final Expando<bool> _holdsConte = Expando('cut holds a conte');

/// Every conte base on [cut] — one in every reachable state, more only
/// where something already went wrong.
List<Layer> storyboardLayersOfCut(Cut cut) => [
  for (final layer in cut.layers)
    if (isConteBase(layer)) layer,
];

/// Whether [cut] may take another storyboard row — false once it has one.
///
/// [exceptLayerId] is the layer being CONVERTED, which does not count
/// against itself: re-applying the kind to the row that already is one is
/// a no-op, not a second row.
bool cutAcceptsAnotherStoryboardLayer(Cut cut, {LayerId? exceptLayerId}) {
  for (final layer in cut.layers) {
    if (isConteBase(layer) && layer.id != exceptLayerId) {
      return false;
    }
  }
  return true;
}

/// One row of a cut's conte group: where it sits, and the layer there.
typedef ConteSeat = ({int seat, Layer row});

/// [cut]'s conte group, TOP ROW FIRST — the order a rail draws it: the
/// members above the base from the farthest (+N) down to the nearest (+1),
/// the base (0), then the members below it from the nearest (−1) to the
/// farthest (−N). Empty when the cut has no conte.
///
/// A seat counts the base's attach group in the cut's own stack — the list
/// keeps a group as `[below…, base, above…]` — its attach rows AND the 공정
/// folders filing them ([attachGroupBaseOf]), each one seat: a rail draws a
/// folder where the timeline's does, over the rows it files.
///
/// 🗣️I-99 (유저 2026-10-28): 「콘티행은 어태치폴더 못가진다는데 그게 일단
/// 버그임. 법 통일해서 가질수있게하고 진행」. ↩️It passed over the folders
/// (「a folder files rows, it is not one」 — 10-08, a rule nobody asked
/// for), and the conte panel drew none of the folders the timeline draws.
///
/// 🚨ONE GROUP PER CUT (I-57, 10-14): a cut is immutable, so its group is
/// what it was the first time it was asked, and every later ask is handed
/// that list ([_conteGroups]). Read off the cut per ask, every ask of the
/// storyboard rail's seat list read the group of every cut of the track
/// again — and that list was 18% of a cut crossing's layout on the AMMI OP
/// (🔬CPU samples, 10-14).
List<ConteSeat> conteGroupOf(Cut cut) =>
    _conteGroups[cut] ??= _conteGroupReadOff(cut);

/// [conteGroupOf]'s answer for each cut instance, held weakly — it goes
/// when the cut does.
final Expando<List<ConteSeat>> _conteGroups = Expando('conte group');

List<ConteSeat> _conteGroupReadOff(Cut cut) {
  final layers = cut.layers;
  final baseIndex = layers.indexWhere(isConteBase);
  if (baseIndex < 0) {
    return const [];
  }
  final base = layers[baseIndex];
  final above = <Layer>[
    for (var index = baseIndex + 1; index < layers.length; index += 1)
      if (attachGroupBaseOf(layers[index], layers) == base.id) layers[index],
  ];
  final below = <Layer>[
    for (var index = baseIndex - 1; index >= 0; index -= 1)
      if (attachGroupBaseOf(layers[index], layers) == base.id) layers[index],
  ];
  return frozenList([
    for (var k = above.length; k >= 1; k -= 1) (seat: k, row: above[k - 1]),
    (seat: 0, row: base),
    for (var k = 1; k <= below.length; k += 1) (seat: -k, row: below[k - 1]),
  ]);
}

/// Where [layerId] sits in [cut]'s conte group; null when it is not in it.
int? conteSeatOf(Cut cut, LayerId layerId) {
  for (final entry in conteGroupOf(cut)) {
    if (entry.row.id == layerId) {
      return entry.seat;
    }
  }
  return null;
}

/// The row at [seat] of [cut]'s conte group; null where the cut holds none
/// there.
Layer? conteRowAtSeat(Cut cut, int seat) =>
    conteRowAtSeatOf(conteGroupOf(cut), seat);

/// The row at [seat] of a conte [group] ([conteGroupOf]) — the question
/// asked of the group itself, by a reader that holds a cut's group and not
/// the cut (the film view's conte row, which is kept by the groups it is
/// laid from).
Layer? conteRowAtSeatOf(List<ConteSeat> group, int seat) {
  for (final entry in group) {
    if (entry.seat == seat) {
      return entry.row;
    }
  }
  return null;
}

/// The seats the conte groups of [cuts] hold between them, TOP ROW FIRST:
/// from the highest attach row any cut has, through the base, to the lowest.
/// The base's seat is always there — a track whose cuts have no conte yet
/// still shows the row its first one will stand on.
List<int> conteSeatsOf(Iterable<Cut> cuts) {
  var top = 0;
  var bottom = 0;
  for (final cut in cuts) {
    final group = conteGroupOf(cut);
    if (group.isEmpty) {
      continue;
    }
    if (group.first.seat > top) {
      top = group.first.seat;
    }
    if (group.last.seat < bottom) {
      bottom = group.last.seat;
    }
  }
  return [for (var seat = top; seat >= bottom; seat -= 1) seat];
}

/// The row that SPEAKS for [seat] on a track, and the cut it stands in: the
/// first of [cuts], in their order, that holds one there — the head the
/// storyboard's rail draws for the seat. Null while no cut has a row there.
({Cut cut, Layer row})? conteHeadAt(Iterable<Cut> cuts, int seat) {
  for (final cut in cuts) {
    final row = conteRowAtSeat(cut, seat);
    if (row != null) {
      return (cut: cut, row: row);
    }
  }
  return null;
}

/// [conteHeadAt]'s row alone.
Layer? conteHeadRowAt(Iterable<Cut> cuts, int seat) =>
    conteHeadAt(cuts, seat)?.row;

/// [conteHeadRowAt] asked of the cuts' conte [groups], in the cuts' order.
Layer? conteHeadRowAmong(Iterable<List<ConteSeat>> groups, int seat) {
  for (final group in groups) {
    final row = conteRowAtSeatOf(group, seat);
    if (row != null) {
      return row;
    }
  }
  return null;
}

/// The rows of [cuts] that wear ONE head, family by family: the rows that
/// sit at one seat of their cuts' conte groups — top seat first.
List<List<LayerId>> conteHeadFamiliesOf(Iterable<Cut> cuts) => [
  for (final seat in conteSeatsOf(cuts)) conteHeadFamilyAt(cuts, seat),
];

/// The family of [conteHeadFamiliesOf] at [seat]: the rows of [cuts] that
/// sit there, in the cuts' order.
List<LayerId> conteHeadFamilyAt(Iterable<Cut> cuts, int seat) => [
  for (final cut in cuts)
    if (conteRowAtSeat(cut, seat) case final row?) row.id,
];
