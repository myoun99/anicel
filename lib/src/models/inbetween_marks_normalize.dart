import 'dart:collection';

import '../core/mapped_or_same.dart';
import 'cut.dart';
import 'layer.dart';
import 'layer_kind.dart';
import 'timeline_exposure.dart';

/// 🗣️F-634 (유저 2026-12-01): 「se레이어 블록에 중간나누기 마크 찍을수있는데
/// 못찍도록. 이유는 se레이어는 셀이 아님.」
///
/// A MARK IS A CEL'S. An inbetween mark is a dot inside a cel's block, so a
/// block of a row that takes none ([LayerKind.takesInbetweenMarks]) puts its
/// marks down — whatever brought them: a press, a key, 자동추가, a paste of a
/// marked run, a file. Held at the write (`ProjectRepository`'s invariants),
/// so no row can be made to hold one, rather than asked at every door.
///
/// A drawing's HEAD mark ([Frame.headMark], I-185) is a cel's too — the
/// rows that take the dots take it — and goes down with them.
///
/// [cut]'s rows, each with the marks its kind takes.
Cut cutWithMarksOnItsCels(Cut cut) {
  final layers = mappedOrSame(cut.layers, layerWithTheMarksItTakes);
  return identical(layers, cut.layers) ? cut : cut.copyWith(layers: layers);
}

/// [layer] with no mark on any of its blocks or its drawings' heads where
/// its kind takes none, and itself — the same instance — where it takes
/// them or holds none.
///
/// A row is immutable and a write that did not touch a track's S rows hands
/// the same ones back, so each row is read once ([_putDown]).
Layer layerWithTheMarksItTakes(Layer layer) => layer.kind.takesInbetweenMarks
    ? layer
    : _putDown[layer] ??= _withNoMarks(layer);

final Expando<Layer> _putDown = Expando('a row with its marks put down');

/// ⛔SECOND: `_spansOnTheirBlocks` (`direction_spans_normalize.dart`) is
/// the same walk — a field put down off a row's blocks and its drawings,
/// the row itself where none held one. Two, so not merged (3의 규칙,
/// CLAUDE.md 절대명령 1); a third such walk merges the three.
Layer _withNoMarks(Layer layer) {
  SplayTreeMap<int, TimelineExposure>? next;
  for (final MapEntry(key: start, value: entry) in layer.timeline.entries) {
    if (entry.breakdownMarks.isNotEmpty) {
      (next ??= SplayTreeMap.of(layer.timeline))[start] = entry.copyWith(
        breakdownMarks: const {},
      );
    }
  }
  final frames = mappedOrSame(
    layer.frames,
    (frame) => frame.headMark == null ? frame : frame.copyWith(headMark: null),
  );
  return next == null && identical(frames, layer.frames)
      ? layer
      : layer.copyWith(timeline: next, frames: frames);
}
