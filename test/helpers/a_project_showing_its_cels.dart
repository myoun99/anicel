import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart'
    show createBareCut;

/// [project] showing each of [cels]: a bare cut, in its first track, for a
/// key's cut it holds none of; in that cut a row of the key's layer where
/// it has none; and in that row the key's picture where the row lists none
/// of that id — so a cel a test keys under names of its own has an owner.
///
/// 🗣️keep-every-save-light-and-every-file-small-Q1 · -Q3 (유저 2026-12-03,
/// 「열 때 걷고, 세션 중 저장도 안 쓴다」 · 「행 · 그림도 같은 법으로」): a
/// save writes no picture no row lists, and an open lets go of it
/// (`CelOwners`). A test of the writer that keys its cels under names of
/// its own hands the save a project that shows them, as a session's
/// project always does.
Project showingCels(Project project, Iterable<BrushFrameKey> cels) {
  final wanted = <CutId, Map<LayerId, Set<FrameId>>>{};
  for (final key in cels) {
    ((wanted[key.cutId] ??= {})[key.layerId] ??= {}).add(key.frameId);
  }
  if (wanted.isEmpty) {
    return project;
  }
  final held = {
    for (final track in project.tracks)
      for (final cut in track.cuts) cut.id,
  };
  Cut shown(Cut cut) {
    final rows = wanted[cut.id];
    if (rows == null) {
      return cut;
    }
    final layers = [...cut.layers];
    for (final MapEntry(key: layerId, value: pictures) in rows.entries) {
      final at = layers.indexWhere((layer) => layer.id == layerId);
      final row = at < 0
          ? Layer(id: layerId, name: layerId.value, frames: const [])
          : layers[at];
      final listed = {for (final frame in row.frames) frame.id};
      final next = row.copyWith(
        frames: [
          ...row.frames,
          for (final id in pictures)
            if (!listed.contains(id))
              Frame(id: id, duration: 1, strokes: const []),
        ],
      );
      if (at < 0) {
        layers.add(next);
      } else {
        layers[at] = next;
      }
    }
    return cut.copyWith(layers: layers);
  }

  final [first, ...rest] = project.tracks;
  return project.copyWith(
    tracks: [
      first.copyWith(
        cuts: [
          for (final cut in first.cuts) shown(cut),
          for (final id in wanted.keys)
            if (!held.contains(id))
              shown(createBareCut(cutId: id, name: id.value)),
        ],
      ),
      for (final track in rest)
        track.copyWith(cuts: [for (final cut in track.cuts) shown(cut)]),
    ],
  );
}
