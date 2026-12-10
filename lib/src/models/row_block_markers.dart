import 'dart:collection';

import '../core/sparse_map.dart' show sparseMapWith;
import 'block_marker.dart';
import 'camera_instruction.dart';
import 'layer.dart';
import 'timeline_coverage.dart' show authoredDrawingBlockAt;
import 'timeline_exposure.dart';

/// One block of a row as its markers stand on it (I-186): where it starts
/// on the row's own axis, how long it is, and its markers by their offsets
/// from its start.
typedef MarkedBlock = ({int start, int length, Map<int, BlockMarker> markers});

/// Whether [layer]'s blocks are its STORED spans — the transition row's —
/// rather than its exposures. A direction row's spans ride its blocks
/// (R27), so its blocks are its exposures as a drawing row's are.
///
/// 🗣️I-186-Q2 (유저 2026-12-04): 「블록이 있는 모든 행(SE · 연출 · 트랜지션
/// 포함)」 — the transition row's blocks take markers too, on its spans.
bool _blocksAreStoredSpans(Layer layer) =>
    layer.kind.carriesInstructions && !layer.kind.spansRideBlocks;

/// The block a person wrote under [frame] on [layer] (its own axis), as its
/// markers read it — an exposure that is no ghost, or a stored span — or
/// null. THE one answer to 「which block holds this cell's marker」, for
/// every row with blocks.
MarkedBlock? markedBlockAt(Layer layer, int frame) {
  if (frame < 0) {
    return null;
  }
  if (_blocksAreStoredSpans(layer)) {
    return switch (instructionSpanCovering(layer.instructions, frame)) {
      final span? => (
        start: span.key,
        length: span.value.length,
        markers: span.value.markers,
      ),
      null => null,
    };
  }
  return switch (authoredDrawingBlockAt(layer.timeline, frame)) {
    final block? => (
      start: block.startIndex,
      length: block.entry.length!,
      markers: block.entry.markers,
    ),
    null => null,
  };
}

/// Every block a person wrote on [layer], in order — what the row's
/// ribbons are drawn from ([markedBlockAt]'s blocks, all of them).
List<MarkedBlock> markedBlocksOf(Layer layer) => _blocksAreStoredSpans(layer)
    ? [
        for (final MapEntry(key: start, value: span)
            in layer.instructions.entries)
          (start: start, length: span.length, markers: span.markers),
      ]
    : [
        for (final MapEntry(key: start, value: block)
            in layer.timeline.entries)
          if (!block.ghost)
            (start: start, length: block.length!, markers: block.markers),
      ];

/// [layer] with each of [frames] (its own axis) given [edit]'s answer for
/// the marker on it — none there when null — or null where no cell
/// changed: a frame on no block a person wrote is passed over, as is one
/// whose marker [edit] hands back as it was.
///
/// THE write of a row's markers, on its exposures or on its stored spans
/// ([markedBlockAt]). ⚠️Each frame is read off what the frames before it
/// left: several may stand on one block, and a move takes a marker off one
/// cell before it puts it on another of the same block.
Layer? layerWithMarkersEdited(
  Layer layer,
  Iterable<int> frames,
  BlockMarker? Function(BlockMarker? held) edit,
) {
  var next = layer;
  for (final frame in frames) {
    final block = markedBlockAt(next, frame);
    if (block == null) {
      continue;
    }
    final offset = frame - block.start;
    final held = block.markers[offset];
    final marker = edit(held);
    if (marker == held) {
      continue;
    }
    next = _withBlockMarkers(
      next,
      block.start,
      sparseMapWith(block.markers, offset, marker),
    );
  }
  return identical(next, layer) ? null : next;
}

/// [layer] with the block starting at [start] holding [markers] instead.
Layer _withBlockMarkers(
  Layer layer,
  int start,
  Map<int, BlockMarker> markers,
) => _blocksAreStoredSpans(layer)
    ? layer.copyWith(
        instructions: SplayTreeMap<int, InstructionEvent>.of(
          layer.instructions,
        )..[start] = layer.instructions[start]!.copyWith(markers: markers),
      )
    : layer.copyWith(
        timeline: SplayTreeMap<int, TimelineExposure>.of(layer.timeline)
          ..[start] = layer.timeline[start]!.copyWith(markers: markers),
      );
