import 'package:collection/collection.dart' show compareAsciiLowerCaseNatural;

import '../core/collection_equality.dart';
import '../core/frozen_collections.dart';
import '../core/mapped_or_same.dart';
import 'cut.dart';
import 'cut_id.dart';
import 'frame.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'layer_link_registry.dart';
import 'project.dart';

/// [frames] in the order their cels are listed and written: by the name
/// [nameOf] files each under (a conte row's unnamed ones too, I-178),
/// the way a file browser orders names — digits by value, letters without
/// case.
///
/// 🚨F-177 (유저 2026-09-22): 「셀 출력시 미리보기의 셀 정렬, 지금 C1,2,3이
/// 있다면 C2,3,1 이런식으로 되있거나 A1,2,2a,3 이렇게 됬으면하는게
/// A1,2,3,4,5,6,7,8,9,2a 이렇게 됨. 즉 정렬을 윈도우 기준? 으로 해줬으면함」.
/// The bank's order is the order the drawings were MADE in — 2a, drawn last,
/// came after 9.
///
/// ⚠️Stable where two names are equal: the namer hands out `A1` and `A1_2`
/// in the order it meets them, and the bank's order still decides that.
List<Frame> inCelOrder(
  List<Frame> frames,
  String? Function(Frame) nameOf,
) {
  final indexed = [for (var i = 0; i < frames.length; i += 1) (frames[i], i)]
    ..sort((a, b) {
      final byName = compareAsciiLowerCaseNatural(
        nameOf(a.$1) ?? '',
        nameOf(b.$1) ?? '',
      );
      return byName != 0 ? byName : a.$2.compareTo(b.$2);
    });
  return [for (final (frame, _) in indexed) frame];
}

/// The numbered cels of [row]'s bank that are shown — on [row] or on a row
/// linked with it ([Layer.celsShownBeside]), so in any of its 겸용 cuts — in
/// the order the cel export writes them ([inCelOrder]). The same list for
/// the same row.
///
/// 🗣️F-781 (유저 2027-01-01): 「겸용컷 통틀어서 마지막인 번호에 … 순서는
/// 출력되는 순서기준으로 마지막」. A cel no row shows is none of them, as it
/// is no cel of the export (F-289 ⑥): a bank keeps the cels of a linked cut
/// that was deleted. Nor is an unnamed drawing, which has no number.
List<Frame> numberedCelsOfItsBank(Layer row) =>
    _numbered[row] ??= _numberedOf(row);

final Expando<List<Frame>> _numbered = Expando('the numbered cels of a bank');

List<Frame> _numberedOf(Layer row) {
  final shown = {..._shownBy(row), ...row.celsShownBeside};
  return frozenList(
    inCelOrder([
      for (final cel in row.frames)
        if (cel.celNumber != null && shown.contains(cel.id)) cel,
    ], (cel) => cel.celNumber),
  );
}

/// The cels [row]'s own blocks show — the same set for the same row.
Set<FrameId> _shownBy(Layer row) => _shown[row] ??= frozenSet({
  for (final shown in celsFirstShownIn(row)) shown.cel,
});

final Expando<Set<FrameId>> _shown = Expando('the cels a row shows');

/// [project] with each row holding what the rows linked with it show
/// ([Layer.celsShownBeside]) — at the one gate every write passes
/// (`ProjectRepository`), so what reads a row alone reads its whole bank,
/// and a row stands anew when one linked with it shows another cel.
///
/// The rows of the timeline that is open are given it, by the rows of every
/// timeline: a 동기컷's stand in the others too, and another is settled as
/// it opens.
///
/// [told] is what this made of the project the write was made on: a cut that
/// is its very cut, and linked with none that is not, is told already.
/// 🔬Every row of 352 cuts of 20 rows, half the film linked with the other,
/// counted anew at each write took nine times the write itself (2027-01-01).
Project projectWithCelsShownBeside(Project project, {Project? told}) {
  final cutById = _cutsOf(project);
  final stale = _cutsToTell(project, cutById, told: told);
  if (stale.isEmpty) {
    return project;
  }
  final registry = project.linkRegistry;
  Layer toldRow(CutId cutId, Layer row) {
    final group = registry.groupOf(cutId: cutId, layerId: row.id);
    if (group == null && row.celsShownBeside.isEmpty) {
      return row;
    }
    final others = [
      for (final member in group?.members ?? const <LayerLinkMember>[])
        if (member.cutId != cutId || member.layerId != row.id)
          if (cutById[member.cutId]?.layers.byId(member.layerId)
              case final other?)
            _shownBy(other),
    ];
    final beside = switch (others) {
      [] => const <FrameId>{},
      [final only] => only,
      _ => {for (final shown in others) ...shown},
    };
    return setEquals(beside, row.celsShownBeside)
        ? row
        : row.copyWith(celsShownBeside: beside);
  }

  final tracks = mappedOrSame(project.tracks, (track) {
    final cuts = mappedOrSame(track.cuts, (cut) {
      if (!stale.contains(cut.id)) {
        return cut;
      }
      final layers = mappedOrSame(cut.layers, (row) => toldRow(cut.id, row));
      return identical(layers, cut.layers) ? cut : cut.copyWith(layers: layers);
    });
    return identical(cuts, track.cuts) ? track : track.copyWith(cuts: cuts);
  });
  return identical(tracks, project.tracks)
      ? project
      : project.copyWith(tracks: tracks);
}

Map<CutId, Cut> _cutsOf(Project project) => {
  for (final track in project.tracksOfEveryTimeline)
    for (final cut in track.cuts) cut.id: cut,
};

/// The cuts of [project] whose rows [told] does not say already: each that
/// is another than [told]'s, each linked with one, and each of a link that
/// came or went — or every one, where another timeline is open.
Set<CutId> _cutsToTell(
  Project project,
  Map<CutId, Cut> cutById, {
  required Project? told,
}) {
  if (told == null || told.currentTimelineId != project.currentTimelineId) {
    return cutById.keys.toSet();
  }
  final registry = project.linkRegistry;
  final changed = [
    ..._groupsNotIn(told.linkRegistry, registry),
    ..._groupsNotIn(registry, told.linkRegistry),
  ];
  if (registry.groups.isEmpty && changed.isEmpty) {
    return const {};
  }
  final was = _cutsOf(told);
  return {
    for (final group in changed)
      for (final member in group.members) member.cutId,
    for (final cut in cutById.values)
      if (!identical(was[cut.id], cut)) ...[
        cut.id,
        for (final row in cut.layers)
          for (final member
              in registry.groupOf(cutId: cut.id, layerId: row.id)?.members ??
                  const <LayerLinkMember>[])
            member.cutId,
      ],
  };
}

/// The groups of [other] that [registry] does not hold as they are.
Iterable<LayerLinkGroup> _groupsNotIn(
  LayerLinkRegistry registry,
  LayerLinkRegistry other,
) {
  if (identical(registry, other)) {
    return const [];
  }
  final held = Set<LayerLinkGroup>.identity()..addAll(registry.groups);
  return other.groups.where((group) => !held.contains(group));
}
