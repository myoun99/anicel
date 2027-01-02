import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;

import '../../models/brush_frame_key.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/cut_sync_alignment.dart' show sheetInkKeyOfCut;
import '../../models/envelope/cut_envelope_ink_keys.dart'
    show envelopeInkKeyOfCut, isEnvelopeInkKey;
import '../../models/layer_link_registry.dart' show LayerLinkMember;
import '../../models/project.dart';
import '../brush_frame_store.dart';
import '../commands/link_mirror.dart' show linkedSiblingsOf;

/// THE CUT EACH CUT'S SHEETS ARE WRITTEN UNDER: whose id the handwriting on
/// them is kept by, in the store and in the file.
///
/// The conte's blocks and the timesheet's pages are a cut's own ([ownOf]);
/// the envelope is one sheet for the whole 겸용 group ([envelopeOf]). And a
/// 동기컷's sheets are its sync's canonical cut's, every one of them: 🗣️
/// I-150-Q3 「실질 같은컷」.
final class SheetPapers {
  SheetPapers(this._project);

  final Project _project;

  /// Every cut of the project, in the order its timelines read them.
  late final Map<CutId, ({int place, Cut cut})> _cuts = {
    for (final (place, cut) in [
      for (final track in _project.tracksOfEveryTimeline) ...track.cuts,
    ].indexed)
      cut.id: (place: place, cut: cut),
  };

  Iterable<CutId> get cuts => _cuts.keys;

  bool holds(CutId cut) => _cuts.containsKey(cut);

  CutId ownOf(CutId cut) => _project.linkRegistry.syncCanonicalOf(cut);

  /// The first of [cut] and its 겸용 siblings, in track order — the order
  /// the envelope prints their lines in — whose own envelope it then is: a
  /// group's cuts need not each count the others in (`linkedSiblingsOf`).
  ///
  /// 🗣️I-150-Q4 (유저 2026-11-03): 「실질 같은컷이기에 타임라인을 넘어 한
  /// 묶음」 — the siblings of every timeline. ↩️Those of the open one alone
  /// were asked till 2027-01-02, and a 동기컷's envelope was another with
  /// each timeline opened. And each of its cuts for the ones IT counts in:
  /// the two had an envelope each, and a file opened again put the writing of
  /// the one on the other's.
  CutId envelopeOf(CutId cut) => _envelopes[cut] ??= _envelopeOf(cut);

  final Map<CutId, CutId> _envelopes = {};

  CutId _envelopeOf(CutId cut) {
    final own = ownOf(cut);
    final asked = _cuts[own]?.cut;
    if (asked == null) {
      return own;
    }
    var first = own;
    for (final sibling in linkedSiblingsOf(asked, _project)) {
      if (_placeOf(sibling) < _placeOf(first)) {
        first = sibling;
      }
    }
    // Each asked stands before the one that asks it: there is an end.
    return switch (ownOf(first)) {
      final paper when paper == own => own,
      final paper => envelopeOf(paper),
    };
  }

  /// Where [cut] is first read: a 동기컷 is one cut, where its first stands.
  int _placeOf(CutId cut) {
    final itself = _project.linkRegistry.syncOf(cut)?.cuts ?? [cut];
    return [
      for (final one in itself) _cuts[one]?.place ?? _cuts.length,
    ].reduce(math.min);
  }

  /// [cuts] in the order the link table's first group of a row of [paper]
  /// says them: a conversion links the rows the 원본 has first, each under
  /// its own.
  List<CutId> _theOriginFirst(List<CutId> cuts, CutId paper) {
    final rows = _project.linkRegistry.groups
        .where((group) => group.members.any((row) => row.cutId == paper))
        .firstOrNull
        ?.members;
    final told = {for (final row in rows ?? const <LayerLinkMember>[]) row.cutId};
    return [
      for (final cut in told)
        if (cuts.contains(cut)) cut,
      for (final cut in cuts)
        if (!told.contains(cut)) cut,
    ];
  }
}

/// A SHEET SHOWS AFTER A STEP WHAT IT SHOWED BEFORE IT: the handwriting the
/// step's cuts read, [was], handed on to the papers they read now — copied
/// where the paper it was on is still one's, and off it where it is no
/// one's. Cuts made one envelope's keep what each had in a box the one
/// whose pictures the others took has not written in, as its cels do (원본
/// 승리). Answers what each store laid, for the undo to take back.
///
/// 🐛Every step asks it (`RepositoryStepScope`), and no command moves a
/// sheet's writing for itself. ↩️A cut deleted, a timeline deleted and a cut
/// out of its sync each did, for a 동기컷's paper — and none for the
/// envelope's: its first cut deleted, moved or unlinked, the group's
/// envelope was blank, and the writing gone for good with the next open
/// (1.0.1 too, card an-envelopes-words-go-as-its-first-cut-goes).
List<CelsLaid> sheetsHandedOn(
  Iterable<BrushFrameStore> stores, {
  required Project was,
  required Project now,
}) {
  if (identical(was, now) ||
      stores.every((store) => store.keepsNone) ||
      identical(was.linkRegistry, now.linkRegistry) &&
          listEquals(_cutsInOrder(was), _cutsInOrder(now))) {
    return const [];
  }
  final before = SheetPapers(was);
  final after = SheetPapers(now);
  final own = _paperChanges(before, after, (papers) => papers.ownOf);
  final envelopes = _paperChanges(before, after, (papers) => papers.envelopeOf);
  return [
    for (final store in stores)
      if ({
            ..._cels(store, own, (key) => !isEnvelopeInkKey(key)),
            ..._cels(store, envelopes, isEnvelopeInkKey),
          }
          case final cels when cels.isNotEmpty)
        store.celsHandedOn(cels),
  ];
}

List<CutId> _cutsInOrder(Project project) => [
  for (final track in project.tracksOfEveryTimeline)
    for (final cut in track.cuts) cut.id,
];

/// By each paper that is to show another than itself, the papers it is to
/// show, the first one's first — none for a paper no cut reads any more, and
/// for a cut come with the step that reads another's: a copy brings what its
/// source's sheets showed, and only a paper keeps it.
Map<CutId, List<CutId>> _paperChanges(
  SheetPapers before,
  SheetPapers after,
  CutId Function(CutId) Function(SheetPapers papers) of,
) {
  final readers = <CutId, List<CutId>>{};
  for (final cut in after.cuts) {
    if (before.holds(cut)) {
      (readers[of(after)(cut)] ??= []).add(cut);
    }
  }
  Set<CutId> shownBy(Iterable<CutId> cuts) => {
    for (final cut in cuts) of(before)(cut),
  };
  final shown = {
    for (final MapEntry(key: paper, value: cuts) in readers.entries)
      paper: switch (shownBy(cuts)) {
        final one when one.length == 1 => one.toList(),
        _ => shownBy(after._theOriginFirst(cuts, paper)).toList(),
      },
  };
  final unread = [
    for (final cut in before.cuts) of(before)(cut),
    for (final cut in after.cuts)
      if (!before.holds(cut) && of(after)(cut) != cut) cut,
  ];
  return {
    for (final MapEntry(key: paper, value: papers) in shown.entries)
      if (!listEquals(papers, [paper])) paper: papers,
    for (final paper in unread)
      if (!shown.containsKey(paper)) paper: const [],
  };
}

/// By each cel of [store] that [changes] are of and [isOne] takes, the cels
/// it is to show the first of.
Map<BrushFrameKey, List<BrushFrameKey>> _cels(
  BrushFrameStore store,
  Map<CutId, List<CutId>> changes,
  bool Function(BrushFrameKey key) isOne,
) {
  final written = {
    for (final cut in {...changes.keys, ...changes.values.expand((it) => it)})
      cut: {...store.celKeysOfCut(cut).where(isOne)},
  };
  return {
    for (final MapEntry(key: paper, value: shown) in changes.entries)
      for (final cel in {
        for (final cut in {paper, ...shown})
          for (final key in written[cut]!) ?sheetInkKeyOfCut(key, paper),
      })
        cel: [
          for (final from in shown)
            if (sheetInkKeyOfCut(cel, from) case final key?
                when written[from]!.contains(key))
              key,
        ],
  };
}

/// The envelopes' writing in [store], a file's just opened, that lies under
/// a cut whose envelope is another's: put on that one in each box it has
/// none in, and gone from where it lay. Whether any was.
///
/// ⏳1.0.1 left it there: a group's writing as another of its cuts came to
/// be the first, and a cut's own as it was made a linked one ([sheetsHandedOn]
/// says why). A box that is in the file and shows nothing was erased, and
/// stays so (유저 2026-12-03: 「지우고 저장한건 사라져야 정상임」).
bool envelopesPutOnTheirPapers(BrushFrameStore store, Project project) {
  final papers = SheetPapers(project);
  final shown = <BrushFrameKey, List<BrushFrameKey>>{};
  for (final key in store.fileCelKeys) {
    final cel = envelopeInkKeyOfCut(key, papers.envelopeOf(key.cutId));
    if (cel != null) {
      (shown[cel] ??= []).add(key);
    }
  }
  shown.removeWhere((cel, lies) => lies.contains(cel));
  store.celsHandedOn({
    ...shown,
    for (final lies in shown.values)
      for (final key in lies) key: const [],
  }).forGood();
  return shown.isNotEmpty;
}
