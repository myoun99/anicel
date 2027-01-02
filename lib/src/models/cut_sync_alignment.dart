import '../core/mapped_or_same.dart';
import 'brush_frame_key.dart';
import 'conte/conte_ink_keys.dart';
import 'cut.dart';
import 'cut_id.dart';
import 'cut_sync.dart';
import 'envelope/cut_envelope_ink_keys.dart' show envelopeInkKeyOfCut;
import 'layer.dart';
import 'layer_folder.dart' show folderStructureProblem;
import 'layer_id.dart';
import 'layer_kind.dart';
import 'layer_link_registry.dart';
import 'project.dart';
import 'timesheet_ink_keys.dart';
import 'track_conte_laying.dart';

/// [source]'s content laid onto [onto]'s ids — 🚨THE ONE LAW of what a
/// 동기컷 ([CutSync]) shares: a sync is made with it
/// (`CreateSyncedCutCommand`) and kept with it
/// ([projectWithItsSyncsAligned]).
///
/// Each row of [source] that [rowOf] names comes across WHOLE under that
/// id — its lanes, its eye, its bank — with what it points at (its folder,
/// the row it attaches to, the rows its effects read) pointed at the rows
/// those came across as. The cut's length, canvas, papers, camera and
/// guides come with them. [onto] keeps its own id, its NAME and its GAP:
/// the place it stands is its timeline's (I-150-Q5: a linked paste is named
/// by where it lands).
///
/// What stays [onto]'s own: a row of a kind that links which no row of
/// [source] comes across as — the empty rows its own track's conte gave it
/// (`conteFillId`) — where it stands, a folder among them with the rows that
/// are in it ([_filedAsHeld]); and the key a row it already held rides its
/// own track's conte by ([Layer.conteKey]), which is that track's structure,
/// not the cut's — one that has none yet takes [source]'s, so a row both
/// tracks are given in a write is one row of both.
Cut syncedCopy(
  Cut source, {
  required Cut onto,
  required Map<LayerId, LayerId> rowOf,
}) {
  final held = {for (final layer in onto.layers) layer.id: layer};
  LayerId? across(LayerId? id) => id == null ? null : rowOf[id];
  final cameAcross = <Layer>[
    for (final row in source.layers)
      if (rowOf[row.id] case final id?)
        row.copyWith(
          id: id,
          folderId: across(row.folderId),
          attachedToLayerId: across(row.attachedToLayerId),
          conteKey: held[id]?.conteKey ?? row.conteKey,
        ).namingRows(across),
  ];
  final crossed = rowOf.values.toSet();
  final own = {
    for (final layer in onto.layers)
      if (layer.kind.linksIntoLinkedCut && !crossed.contains(layer.id))
        layer.id,
  };
  List<Layer> withItsOwn(List<Layer> rows) =>
      own.isEmpty ? rows : _withRowsAsHeld(rows, onto.layers, own: own);
  final filed = withItsOwn(_filedAsHeld(cameAcross, held: held, own: own));
  return onto.copyWith(
    layers: folderStructureProblem(filed) == null
        ? filed
        : withItsOwn(cameAcross),
    duration: source.duration,
    canvasSize: source.canvasSize,
    metadata: source.metadata,
    camera: source.camera.namingRows(across),
    guides: source.guides,
  );
}

/// [rows] with the ones of [held] that [own] names — its cut's own — among
/// them, each over what it stood over there; a folder over all that is in it.
List<Layer> _withRowsAsHeld(
  List<Layer> rows,
  List<Layer> held, {
  required Set<LayerId> own,
}) {
  final next = [...rows];
  for (final (index, layer) in held.indexed) {
    if (!own.contains(layer.id)) {
      continue;
    }
    final under = {for (final row in held.take(index)) row.id};
    final inIt = next.lastIndexWhere((row) => row.folderId == layer.id);
    next.insert(
      inIt >= 0
          ? inIt + 1
          : next.lastIndexWhere((row) => under.contains(row.id)) + 1,
      layer,
    );
  }
  return next;
}

/// [rows], come across to a cut, with each that was in a folder of the cut's
/// [own], as [held] has it, in it still — where that one stands where the row
/// has come to stand.
///
/// ↩️Each took the folder it is in in the other timeline — none, where the
/// folder is its own track's conte's alone — and the track took that for its
/// rows moved out: an edit of the cut in one timeline took the other's folder
/// out of every cut of it, and its undo left one more (2027-01-02, 1.0.1
/// too).
List<Layer> _filedAsHeld(
  List<Layer> rows, {
  required Map<LayerId, Layer> held,
  required Set<LayerId> own,
}) => mappedOrSame(rows, (row) {
  final folder = held[row.id]?.folderId;
  for (var at = folder; own.contains(at); at = held[at]!.folderId) {
    if (held[at]!.folderId == row.folderId) {
      return row.copyWith(folderId: folder);
    }
  }
  return row;
});

/// Which row of [onto] each row of [source] is, for [syncedCopy]: a linked
/// row's counterpart ([LayerLinkRegistry.counterpartIn]) — and, of a kind
/// that never links (a row this build cannot read, [LayerKind.unread]), the
/// n-th of that kind is the n-th, a row [onto] lacks taken under
/// [syncedRowId]. A row that links and has no counterpart in [onto] is no
/// row of it: it is left out.
Map<LayerId, LayerId> syncedRowsOf(
  Cut source, {
  required Cut onto,
  required LayerLinkRegistry registry,
}) {
  final held = {for (final layer in onto.layers) layer.id};
  final rowOf = <LayerId, LayerId>{};
  for (final row in source.layers) {
    final counterpart = registry.counterpartIn(
      cutId: source.id,
      layerId: row.id,
      targetCutId: onto.id,
    );
    if (counterpart != null && held.contains(counterpart)) {
      rowOf[row.id] = counterpart;
    }
  }
  final claimed = rowOf.values.toSet();
  final spare = <LayerKind, List<LayerId>>{};
  for (final layer in onto.layers) {
    if (!layer.kind.linksIntoLinkedCut && !claimed.contains(layer.id)) {
      spare.putIfAbsent(layer.kind, () => []).add(layer.id);
    }
  }
  final seen = <LayerKind, int>{};
  for (final row in source.layers) {
    if (row.kind.linksIntoLinkedCut || rowOf.containsKey(row.id)) {
      continue;
    }
    final nth = seen[row.kind] ?? 0;
    seen[row.kind] = nth + 1;
    final pool = spare[row.kind] ?? const <LayerId>[];
    rowOf[row.id] = nth < pool.length ? pool[nth] : syncedRowId(row, onto.id);
  }
  return rowOf;
}

/// The id a row of a kind that never links takes in the synced cut [cutId]
/// when that cut lacks it — the same every time, so a step and its redo
/// make the same row.
LayerId syncedRowId(Layer row, CutId cutId) =>
    LayerId('synced:${row.id.value}@${cutId.value}');

/// [after] — what a write made of [before], or a whole step's writes
/// (`ProjectRepository.asOneConteWrite`) — with every 동기컷 one again:
/// the cut of a sync the write changed lays its content onto the others
/// ([syncedCopy]). Of two it changed, the one in the timeline open; of a
/// sync it only ADDED a cut to, the cuts already there — one that just
/// arrived adopts, never gives.
///
/// Changed means changed: a cut the write rebuilt equal is not one (a walk
/// over every row list rebuilds every cut).
///
/// ⛔Not the write-time invariants' pass: what a timeline's own track does
/// to a cut — the のりしろ its transitions ask — is laid by that pass when
/// the timeline is the open one, so this runs BEFORE it and carries what
/// the step wrote. The conte alone goes across as laid
/// ([projectWithItsSyncedContesLaid]).
Project projectWithItsSyncsAligned(Project before, Project after) {
  final registry = after.linkRegistry;
  if (registry.syncs.isEmpty || identical(before.timelines, after.timelines)) {
    return after;
  }
  final named = {for (final sync in registry.syncs) ...sync.cuts};
  final was = _cutsNamed(before, named);
  final now = _cutsNamed(after, named);
  final open = {
    for (final track in after.tracks)
      for (final cut in track.cuts)
        if (named.contains(cut.id)) cut.id,
  };
  final laid = <CutId, Cut>{};
  for (final sync in registry.syncs) {
    final present = [for (final id in sync.cuts) ?now[id]];
    final source = _sourceOf(present, was: was, open: open);
    if (source == null) {
      continue;
    }
    for (final cut in present) {
      if (identical(cut, source)) {
        continue;
      }
      final next = syncedCopy(
        source,
        onto: cut,
        rowOf: syncedRowsOf(source, onto: cut, registry: registry),
      );
      if (next != cut) {
        laid[cut.id] = next;
      }
    }
  }
  if (laid.isEmpty) {
    return after;
  }
  return after.withTracksOfEveryTimeline(
    (tracks) => mappedOrSame(tracks, (track) {
      final cuts = mappedOrSame(track.cuts, (cut) => laid[cut.id] ?? cut);
      return identical(cuts, track.cuts) ? track : track.copyWith(cuts: cuts);
    }),
  );
}

/// [written] with its tracks' contes laid ([projectWithItsContesLaid]) and
/// what that made of a 동기컷's conte carried to the cuts it is one with,
/// into their tracks' structures, and on from there — till nothing moves.
/// [before] is the project the write was made on.
///
/// 🗣️I-150-Q3 「실질 같은컷」: a 동기컷 is one cut, its conte's rows in one
/// order under one set of heads, and a track's conte is one structure
/// (F-343). ↩️The open timeline's alone was laid, after the syncs were one
/// again: a row moved on a cut BESIDE the synced one took its new name into
/// the other timeline and not its seat, the undo turned the seats there
/// round, and what the structure put on a cut linked in crossed only with
/// the next edit, which no undo took back (저장's random hunt 2027-01-01,
/// cards a-synced-cut-keeps-another-seat-for-its-conte-rows-in-the-other-
/// timeline and a-synced-cuts-conte-row-takes-another-timelines-head).
///
/// The rows both tracks' structures give the cuts of another 동기컷 are made
/// one layer, as the cut's other rows are: what is drawn on one is on the
/// other.
///
/// A change goes from one timeline to the next, so there are as many rounds
/// as timelines at most.
Project projectWithItsSyncedContesLaid(
  Project written, {
  required Project before,
  required Cut? Function(CutId cutId) settledCut,
}) {
  // ↩️The open timeline's alone: the undo of the one sync there was gave the
  // rows of the other timeline their heads back and not its track, and the
  // timeline put the track's on them as it opened (검증/서피스 2027-01-02).
  if (written.linkRegistry.syncs.isEmpty) {
    return projectWithItsContesLaid(
      written,
      settledCut: settledCut,
      before: before,
    );
  }
  var told = written;
  var stood = before;
  var laid = projectWithItsTracksLaid(written, settledCut: settledCut);
  for (var round = 0; round < written.timelines.length; round += 1) {
    final carried = projectWithItsSyncsAligned(told, laid);
    final was = cutsOfEveryTimelineById(laid);
    final next = projectWithItsTracksLaid(
      carried,
      settledCut: (cutId) => was[cutId],
      before: stood,
    );
    if (identical(next, laid)) {
      break;
    }
    told = carried;
    stood = laid = next;
  }
  return projectWithTheRowsGivenLinked(written, laid: laid);
}

/// The cut of [present] whose content the others take — null when the
/// write changed none of them, or there is no sync of two yet.
Cut? _sourceOf(
  List<Cut> present, {
  required Map<CutId, Cut> was,
  required Set<CutId> open,
}) {
  if (present.length < 2) {
    return null;
  }
  bool edited(Cut cut) => switch (was[cut.id]) {
    null => false,
    final old => !identical(old, cut) && old != cut,
  };
  final changed = present.where(edited).toList();
  if (changed.isNotEmpty) {
    return changed.where((cut) => open.contains(cut.id)).firstOrNull ??
        changed.first;
  }
  final arrived = present.any((cut) => was[cut.id] == null);
  return arrived
      ? present.where((cut) => was[cut.id] != null).firstOrNull
      : null;
}

/// The cuts of [project] [ids] names, in whichever timeline they stand.
Map<CutId, Cut> _cutsNamed(Project project, Set<CutId> ids) => {
  for (final track in project.tracksOfEveryTimeline)
    for (final cut in track.cuts)
      if (ids.contains(cut.id)) cut.id: cut,
};

/// [key] as its store keeps it: a synced cut's sheets are ONE paper — the
/// conte's block handwriting, the timesheet's pages and the envelope's boxes
/// are kept under the sync's canonical cut
/// ([LayerLinkRegistry.syncCanonicalOf]), the same block, the same page, the
/// same box. [key] itself for any other.
///
/// 🗣️I-150-Q3 「실질 같은컷」: what is written on one cut's sheet is on the
/// other's. 🗣️I-150-Q4 (유저 2026-11-03): 「동기컷으로서 답하자면 실질
/// 같은컷이기에 타임라인을 넘어 한 묶음」 — the envelope too. ↩️It was left to
/// its owner (`cutEnvelopeInkOwner`), which is found in the open timeline
/// only: a 동기컷's envelope was one per timeline.
BrushFrameKey syncedSheetInkKey(LayerLinkRegistry registry, BrushFrameKey key) {
  final canonical = registry.syncCanonicalOf(key.cutId);
  if (canonical == key.cutId) {
    return key;
  }
  return sheetInkKeyOfCut(key, canonical) ?? key;
}

/// [key]'s sheet ink — the same block of the conte, the same page of the
/// timesheet, the same box of the envelope — on the cut [cutId] instead;
/// null for a key that is none of them.
BrushFrameKey? sheetInkKeyOfCut(BrushFrameKey key, CutId cutId) {
  if (conteInkRowIdOf(key) case final inkId?) {
    return conteInkRowKey(cutId, inkId);
  }
  return timesheetInkKeyOfCut(key, cutId) ?? envelopeInkKeyOfCut(key, cutId);
}
