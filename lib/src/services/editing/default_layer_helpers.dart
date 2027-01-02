import 'dart:math' as math;

import '../../models/attached_layer_resolve.dart' show isSyncedAttachedLayer;
import '../../models/covering_storyboard_normalize.dart'
    show timelineMadeAConte;
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_mark.dart';
import '../../models/layer_section_defaults.dart' show firstUnusedLayerName;
import '../../models/project.dart';
import '../../models/timeline_coverage.dart'
    show drawingBlocks, exposedFrameIdAt;
import '../../models/timeline_exposure.dart';
import '../../models/track_transitions.dart' show cutTransitionHandlesIn;
import '../project_lookup.dart' show requireCut, requireLayerAnywhere;

LayerId defaultLayerIdForSequence(int sequence) {
  if (sequence < 1) {
    throw ArgumentError.value(
      sequence,
      'sequence',
      'Default layer id sequence must be positive.',
    );
  }
  return LayerId('default-layer-$sequence');
}

String celLayerNameForIndex(int index) {
  if (index < 0) {
    throw ArgumentError.value(
      index,
      'index',
      'Cel layer name index must be non-negative.',
    );
  }

  var value = index;
  var name = '';
  do {
    final letter = String.fromCharCode('A'.codeUnitAt(0) + (value % 26));
    name = letter + name;
    value = (value ~/ 26) - 1;
  } while (value >= 0);

  return name;
}

String nextCelLayerNameForCut(Cut cut) => firstUnusedLayerName(
  cut.layers,
  celLayerNameForIndex,
  // Cels count from A, which is index ZERO — the other rows start at 1.
  firstIndex: 0,
);

/// The name a new IMAGE row takes in [cut]: BG while the cut has none, then
/// BOOK — and BOOK again for every one after, the SAME name stacked.
///
/// 🗣️유저 2026-09-25: 「같은이름쌓기로 가자. 지금처럼 중복허용으로. BG가없으면
/// BG만들고, BG있으면 BOOK으로 쌓도록 … 앞으로 레이어이름BOOK고정에
/// 프레임이름으로 북 구분하게 할거야」. ⛔So no number and no skipping: the
/// books tell themselves apart by their FRAME names (BOOK1, BOOK2), and a
/// cel's A/B/C ([nextCelLayerNameForCut]) is not a picture's name.
String nextImageLayerNameForCut(Cut cut) =>
    cut.layers.any((layer) => layer.name == 'BG') ? 'BOOK' : 'BG';

Layer createDefaultAnimationLayer({
  required LayerId layerId,
  required Cut cut,
}) {
  // A new cel layer is all empty cells ("X" everywhere): emptiness needs no
  // timeline entry in the unified model.
  return Layer(
    id: layerId,
    name: nextCelLayerNameForCut(cut),
    frames: const [],
    timeline: const {},
  );
}

/// A COVERING layer ([LayerKind.coversWithoutGaps]) is born covering its
/// cut — one cell, edge to edge (user's rule 2026-07-27 for storyboard;
/// the image layer speaks the same grammar).
///
/// These rows have no empty cells at all: there is no "X" in their world,
/// so a drawing holds to the end of the cut the way a division does.
/// Starting full is what makes that true from the first instant instead
/// of after the first edit — the cut cannot then shrink past it
/// ([minimumCutDurationFor]), and the coverage rule never meets a hole.
///
/// ↩️The IMAGE row can lose its picture afterwards (F-98, 유저 2026-09-12:
/// 「생성하면 기본적으로 프레임 생성되는건 그대로지만 삭제가능하도록」) — a
/// whole row with nothing on it, never a hole inside one.
Layer createCoveringLayer({
  required LayerId layerId,
  required FrameId frameId,
  required Cut cut,
  LayerKind kind = LayerKind.storyboard,
}) {
  assert(kind.coversWithoutGaps);
  final cel = coveringCelFor(frameId: frameId, cutDuration: cut.duration);
  return Layer(
    id: layerId,
    // A picture row takes a picture's name, a conte row its own — 🗣️F-76
    // (유저 2026-09-11): 「스토리보드레이어의 레이어생성시 이름, 셀 이름
    // 규칙따르는게아니라 Conte 라고 되도록」. A cut holds one conte row
    // ([LayerKind.isSingletonPerCut]), so the name needs no number. ⛔Not
    // [LayerKind.unnamedCelIsTheLayer]: what a row is CALLED and what its
    // unnamed cel IS are two questions, whatever answers them alike today.
    name: kind == LayerKind.image
        ? nextImageLayerNameForCut(cut)
        : conteRowBornName,
    kind: kind,
    frames: [cel.frame],
    timeline: cel.timeline,
  );
}

/// The name a conte row is born with (F-76) — and what a track's conte row
/// is called while none of its cuts has one (`trackConteRowName`): one word,
/// not the program language's word for the kind. 🗣️F-322 (유저 2026-10-09):
/// 「처음 이름이 한글로 콘티이고 칸 생성 하고나면 Conte로 바뀌는데 그냥 통일.
/// 멋대로 한글로 콘티라고 하지말것」.
const String conteRowBornName = 'Conte';

/// The one cel a COVERING row is born with over a cut of [cutDuration]
/// frames, and its exposure edge to edge — what [createCoveringLayer] makes
/// a row of, and what a 겸용 cut's conte row is born with (F-99).
({Frame frame, Map<int, TimelineExposure> timeline}) coveringCelFor({
  required FrameId frameId,
  required int cutDuration,
}) {
  final duration = cutDuration < 1 ? 1 : cutDuration;
  return (
    frame: Frame(id: frameId, duration: duration),
    timeline: {0: TimelineExposure.drawing(frameId, length: duration)},
  );
}

/// The cel [source]'s 겸용 copy is born covering a cut of [cutDuration]
/// frames with — [frameId], its fresh panel (F-99) — and the cel of
/// [source] whose picture it is born with, null for a blank one. Every
/// command that makes a 겸용 copy of a covering row asks this.
///
/// 🗣️I-120-Q24 (유저 2026-11-07 「참조 행의 겸용 복사본은 같은 파일 그림의
/// 셀로 태어난다」): a reference row's copy is born showing the picture of the
/// file its source shows — still a cel of its own, unnamed and no other
/// cut's (F-98) — as the row was born with it when the file came in. So
/// every cel of the bank the two share stays a picture of the file, and the
/// row's 参照 header stands in every cut (`referenceRedrawFor`). ↩️It was
/// born blank, which took that header off every cut of the row.
({Frame frame, Map<int, TimelineExposure> timeline, Frame? picturedFrom})
linkedCopyCoveringCelFor(
  Layer source, {
  required FrameId frameId,
  required int cutDuration,
}) {
  final cel = coveringCelFor(frameId: frameId, cutDuration: cutDuration);
  final shownId = source.mediaReference == null
      ? null
      : exposedFrameIdAt(source.timeline, 0);
  final shown = shownId == null ? null : source.frameById(shownId);
  if (shown?.filePicture == null) {
    return (frame: cel.frame, timeline: cel.timeline, picturedFrom: null);
  }
  return (
    frame: cel.frame.copyWith(
      filePicture: shown!.filePicture,
      layers: shown.layers,
    ),
    timeline: cel.timeline,
    picturedFrom: shown,
  );
}

/// A row of a drawing [kind] made from nothing: a covering kind born over
/// its cut in the one cel [coveringFrameId] names, an animation row with its
/// default cels — and either wearing its kind's label (F-76,
/// [LayerMark.bornOfKind]).
///
/// ONE birth for the layer panel's Add Layer and for the conte row a
/// picture's first stroke makes on a cut that has none.
Layer bornRowOfKind(
  LayerKind kind, {
  required LayerId layerId,
  required FrameId Function() coveringFrameId,
  required Cut cut,
}) =>
    (kind.coversWithoutGaps
            ? createCoveringLayer(
                layerId: layerId,
                frameId: coveringFrameId(),
                cut: cut,
                kind: kind,
              )
            : createDefaultAnimationLayer(layerId: layerId, cut: cut))
        .copyWith(mark: LayerMark.bornOfKind(kind));

/// How long the cut of [row] is once [row] is its conte: to the end of the
/// last block, where that is past the cut's own.
///
/// 🗣️a-row-made-conte-takes-its-cut-to-its-last-block (유저 2027-01-02):
/// 「컷이 거기까지 길어짐. 근데 애초에 콘티로 바꾼 순간 길어지도록. 그게
/// 직관적이니까」 — and of a block that only runs on past the end: 「블록이
/// 우선이긴해」. ↩️That one was cut short, and one past the end stood there
/// till the first comma took the cut out to it.
int cutLengthToTheLastBlockOf(
  Project project,
  ({CutId cutId, LayerId layerId}) row,
) {
  final layer = requireLayerAnywhere(project, row.layerId);
  final duration = requireCut(project, row.cutId).duration;
  // A synced row's timing is its base's.
  final last = isSyncedAttachedLayer(layer)
      ? null
      : drawingBlocks(
          layer.timeline,
        ).where((block) => !block.entry.ghost).lastOrNull;
  final head = cutTransitionHandlesIn(project, row.cutId).head;
  return last == null
      ? duration
      : math.max(duration, last.endIndexExclusive - head);
}

/// The row [row] laid over the whole of its cut, as one that turns into the
/// conte is.
///
/// A storyboard row TILES its cut, so a row that becomes one is filled
/// to cover before it changes kind ([timelineMadeAConte]) — otherwise its
/// holes would show as "X" cells in the timeline while the strip, which
/// reads the coverage rule, showed none. An empty row takes a fresh blank
/// panel, [mintCel] its cel's id, which is what a new storyboard row is born
/// with — one riding another is a conte's row with nothing on it, and stays
/// that.
///
/// ↩️It took a whole new storyboard row's place (#752), the row's name
/// carried over and nothing else — what the row wears went, its label
/// first (F-424). The panel is the birth's; the row stays the row.
/// ↩️The panel stood alone in its bank: a cut linked with this one lost
/// every cel it showed there (상담 2027-01-01).
Layer rowCoveringItsCut(
  Project project,
  ({CutId cutId, LayerId layerId}) row, {
  required FrameId Function() mintCel,
}) {
  final layer = requireLayerAnywhere(project, row.layerId);
  // A synced row's timing is its base's.
  if (isSyncedAttachedLayer(layer) ||
      (isAttachedLayer(layer) && layer.timeline.isEmpty)) {
    return layer;
  }
  final cutDuration = requireCut(project, row.cutId).duration;
  Frame? made;
  final timeline = timelineMadeAConte(
    layer.timeline,
    cutDuration: cutDuration,
    // The row's drawings stay where they are in the cut's frames; its
    // panels take the conte's timing from where the conte starts in them —
    // after the のりしろ an arriving O.L asks for (F-227).
    handles: cutTransitionHandlesIn(project, row.cutId),
    blank: () {
      final cel = coveringCelFor(frameId: mintCel(), cutDuration: cutDuration);
      made = cel.frame;
      return cel.timeline.values.single;
    },
  );
  return layer.copyWith(
    frames: [...layer.frames, ?made],
    timeline: timeline,
  );
}
