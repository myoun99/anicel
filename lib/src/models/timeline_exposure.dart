import '../core/collection_equality.dart';
import '../core/frozen_collections.dart';
import 'block_marker.dart';
import 'exposure_instruction.dart';
import 'exposure_memo.dart';
import 'frame.dart' show InbetweenMark;
import 'frame_id.dart';
import 'timeline_exposure_type.dart';
import 'timeline_run_behavior.dart';

/// One authored timeline entry: a drawing block start (frame + an explicit
/// hold length in frames).
///
/// The hold length lives HERE, not on `Frame.duration`: linked uses of the
/// same frame at different timeline positions can hold for different
/// lengths. A drawing at index `s` covers `[s, s + length)`; indexes not
/// covered by any drawing are empty ("X" cells) without any entry existing.
///
/// UI-R9 #8: the inbetween DOTS (중간나누기 ○ ●) are BLOCK-OWNED now —
/// [breakdownMarks] inside the entry, so they ride every move/copy of
/// the block for free. The standalone `mark` entry type is retired
/// (free-floating dots on empty cells are no longer a thing; want one
/// there, author an unnamed frame). Legacy mark entries migrate on load:
/// covered marks fold into their block's offsets, free marks drop.
class TimelineExposure {
  const TimelineExposure.drawing(
    FrameId this.frameId, {
    required int this.length,
    this.ghostOf,
    this.breakdownMarks = const {},
    this.markers = const {},
    this.mirrorMarkers = const {},
    this.memo,
    this.instruction,
    this.startEdge = TimelineRunEdgeMark.none,
    this.endEdge = TimelineRunEdgeMark.none,
  }) : type = TimelineExposureType.drawing,
       assert(length >= 1, 'Drawing exposure length must be at least 1.');

  final TimelineExposureType type;
  final FrameId? frameId;

  /// Hold length in frames; non-null iff [type] is drawing.
  final int? length;

  /// A DERIVED exposure (UI-R8/UI-R9, TVP-style hold/repeat edges):
  /// synthesized by the run-behavior rederive pass — never authored
  /// directly, wiped and rebuilt on every timeline edit. Ghosts share the
  /// source's frameId (drawing at a ghost index edits the source) and
  /// render dimmed on the timeline cells only; playback and the canvas
  /// treat them as ordinary exposures.
  bool get ghost => ghostOf != null;

  /// The edge property this ghost was derived from; null on an authored
  /// entry — the one field says both whether and what.
  final TimelineRunEdgeGhost? ghostOf;

  /// The inbetween DOTS (중간나누기) inside this block: the mark each wears,
  /// by its offset from the block start — ascending, each in `1..length-1`
  /// (offset 0 is the drawing itself), one mark to a cell (I-130: 「모양이
  /// 다를뿐인 같은 중간나누기」). Owned by the block: moves/copies carry
  /// them, and a length shrink through [copyWith] drops the offsets it cut
  /// off ([copyWith] and [fromJson] normalize; direct const construction
  /// trusts the caller).
  final Map<int, InbetweenMark> breakdownMarks;

  /// Where [breakdownMarks]' dots stand, ascending — whatever they wear.
  List<int> get breakdownOffsets => [...breakdownMarks.keys];

  /// The MARKERS on this block's cells (I-186): each by its offset from the
  /// block start — ascending, each in `0..length-1`, one to a cell. Unlike a
  /// dot, one may stand on the drawing's own cell (유저: 「양끝에선 실루엣에
  /// 맞춰서」). Owned by the block as [breakdownMarks] are and moved by the
  /// same shift (유저: 「마크 움직이는건 중간나누기 마크랑 동일규칙」),
  /// [atLengthKeepingCellsToItsEnd]. Ghost entries never hold one — a note,
  /// like [memo], with nothing there to author against.
  final Map<int, BlockMarker> markers;

  /// The MARKERS each SYNCED attach row puts on this block (I-186): by the
  /// cel that row shows here — its link of this block's drawing
  /// (`Layer.baseFrameLinks`) — each that row's [markers] of the block,
  /// held as they are and moved by the same shift.
  ///
  /// 🗣️I-186-Q4 (유저 2026-12-08): 「베이스의 블록에, 싱크행마다 따로」 — as
  /// an ordinary row's, block by block (the two A's of A-B-A each their
  /// own), riding the base block's moves and stretches. So they live on the
  /// base's block, as [markers] do, and a synced row reads its own out
  /// (`attachedDisplayTimeline`). ↩️A synced row showed its base's
  /// [markers] and took none of its own.
  ///
  /// ⚠️By the CEL, not the row: a copy that takes a synced row with its
  /// base maps both sides of the link by cel, so the key goes with the copy
  /// ([withFramesRenamed]); a base copied without its rows has no cel the
  /// key maps to, and keeps none. Ghost entries never hold one.
  final Map<FrameId, Map<int, BlockMarker>> mirrorMarkers;

  /// The first cell a dot may stand on: offset 0 is the drawing itself.
  static const _firstDotCell = 1;

  /// The first cell a marker may stand on: the drawing's own.
  static const _firstMarkerCell = 0;

  /// What a block holds by the cell — [cells] — as it stands on a block
  /// that starts [cut] cells into it: each moved back [cut], and the ones
  /// that land before [firstCell] gone. A negative [cut] is a head that grew
  /// ([atLengthKeepingCellsToItsEnd]).
  ///
  /// THE one shift for every block that loses its head: the tail a band's X
  /// leaves and the back half of a split ([atLengthKeepingCellsToItsEnd]),
  /// a repeat's part a wall cuts into ([marksPastCut]). ↩️Each of the three
  /// spelled it (I-130 found them carrying the mark).
  static Map<int, T> _cellsPastCut<T>(
    Map<int, T> cells,
    int cut, {
    required int firstCell,
  }) => {
    for (final MapEntry(key: offset, value: held) in cells.entries)
      if (offset - cut >= firstCell) offset - cut: held,
  };

  /// A block's dots past [cut] ([_cellsPastCut]): the one the new head
  /// lands on is gone, as it is the drawing there. A marker the head lands
  /// on stays, on the head ([atLengthKeepingCellsToItsEnd]).
  static Map<int, InbetweenMark> marksPastCut(
    Map<int, InbetweenMark> marks,
    int cut,
  ) => _cellsPastCut(marks, cut, firstCell: _firstDotCell);

  /// This block's memo, or null when it carries none. BLOCK-OWNED like
  /// [breakdownMarks] — moves and copies carry it, re-exposing the same
  /// drawing gets its own, and a linked cut's local timeline keeps its own
  /// without any mirroring rule. Ghost entries never hold one: they are
  /// rederived from a run behaviour on every edit, so there is nothing
  /// there to author against.
  final ExposureMemo? memo;

  /// This block's instruction — the span a DIRECTION row's block is (R27,
  /// [ExposureInstruction]) — or null on every other row. BLOCK-OWNED like
  /// [memo]: moves, copies and links carry it, so a linked block keeps its
  /// own. Ghost entries never hold one — a ghost is a hold's projection, not
  /// a span.
  final ExposureInstruction? instruction;

  /// This block's share of its glued run's START-side and END-side edge
  /// properties (F-134 — see [TimelineRunEdgeMark]). BLOCK-OWNED like
  /// [breakdownMarks] and [memo]: moves, copies and relinks carry them.
  /// Ghost entries never hold one — a ghost is a property's output, not a
  /// block of the run.
  final TimelineRunEdgeMark startEdge;
  final TimelineRunEdgeMark endEdge;

  /// The mark on [side].
  TimelineRunEdgeMark edgeMark(TimelineRunEdgeSide side) =>
      side == TimelineRunEdgeSide.start ? startEdge : endEdge;

  /// [cells] on a block [length] long: ascending, the ones before
  /// [firstCell] or past the end gone — what [copyWith] and [fromJson] keep
  /// of the dots and of the markers.
  static Map<int, T> _normalizedCells<T>(
    Map<int, T> cells,
    int length, {
    required int firstCell,
  }) {
    if (cells.isEmpty) {
      return const {};
    }
    final kept = [
      for (final offset in cells.keys)
        if (offset >= firstCell && offset < length) offset,
    ]..sort();
    return frozenMapOrSame(cells, {
      for (final offset in kept) offset: cells[offset] as T,
    });
  }

  /// [mirrors] on a block [length] long: each row's markers kept as
  /// [markers] are ([_normalizedCells]), and a row left with none gone.
  static Map<FrameId, Map<int, BlockMarker>> _normalizedMirrors(
    Map<FrameId, Map<int, BlockMarker>> mirrors,
    int length,
  ) => mirrors.isEmpty
      ? const {}
      : frozenMapOrSame(mirrors, {
          for (final MapEntry(key: cel, value: markers) in mirrors.entries)
            if (_normalizedCells(markers, length, firstCell: _firstMarkerCell)
                case final kept when kept.isNotEmpty)
              cel: kept,
        });

  /// Whether [a] and [b] hold the same rows' markers, each as the other.
  static bool _sameMirrors(
    Map<FrameId, Map<int, BlockMarker>> a,
    Map<FrameId, Map<int, BlockMarker>> b,
  ) =>
      a.length == b.length &&
      a.entries.every(
        (row) => switch (b[row.key]) {
          final other? => mapEquals(row.value, other),
          null => false,
        },
      );

  /// The key a file writes [mark]'s dots under, as a list of offsets.
  ///
  /// ↩️`breakdown` held the one mark there was before I-130, the filled ●
  /// — mark 2 now — so it goes on holding it: a file written before reads
  /// as it showed.
  static String _breakdownKey(InbetweenMark mark) => switch (mark) {
    InbetweenMark.one => 'breakdown1',
    InbetweenMark.two => 'breakdown',
  };

  /// Where the dots that wear [mark] stand, ascending.
  List<int> _offsetsWearing(InbetweenMark mark) => [
    for (final MapEntry(key: offset, value: wears) in breakdownMarks.entries)
      if (wears == mark) offset,
  ];

  /// The dots an entry's [json] writes, as they are written — the ONE
  /// reader of them, for [fromJson] and the layer's own timeline decoder.
  /// What its length cuts off is [copyWith]'s to drop.
  static Map<int, InbetweenMark> breakdownMarksFromJson(
    Map<String, dynamic> json,
  ) => {
    for (final mark in InbetweenMark.values)
      for (final offset
          in json[_breakdownKey(mark)] as List<dynamic>? ?? const [])
        offset as int: mark,
  };

  /// The markers an entry's [json] writes — the ONE reader of them, for
  /// [fromJson] and the layer's own timeline decoder, as
  /// [breakdownMarksFromJson] is of the dots. What its length cuts off is
  /// [copyWith]'s to drop.
  static Map<int, BlockMarker> markersFromJson(Map<String, dynamic> json) => {
    for (final marker in json['markers'] as List<dynamic>? ?? const [])
      (marker as Map<String, dynamic>)['at'] as int: BlockMarker.fromJson(
        marker,
      ),
  };

  /// The synced rows' markers an entry's [json] writes, by the cel each
  /// row shows ([mirrorMarkers]) — the ONE reader of them, as
  /// [markersFromJson] is of the block's own.
  static Map<FrameId, Map<int, BlockMarker>> mirrorMarkersFromJson(
    Map<String, dynamic> json,
  ) => {
    for (final mirror in json['mirrorMarkers'] as List<dynamic>? ?? const [])
      FrameId.fromJson(
        (mirror as Map<String, dynamic>)['cel'] as Map<String, dynamic>,
      ): markersFromJson(mirror),
  };

  bool get isDrawing => type == TimelineExposureType.drawing;

  TimelineExposure copyWith({
    FrameId? frameId,
    int? length,
    Map<int, InbetweenMark>? breakdownMarks,
    Map<int, BlockMarker>? markers,
    Map<FrameId, Map<int, BlockMarker>>? mirrorMarkers,
    ExposureMemo? Function()? memo,
    ExposureInstruction? Function()? instruction,
    TimelineRunEdgeMark? startEdge,
    TimelineRunEdgeMark? endEdge,
  }) {
    final nextLength = length ?? this.length!;
    return TimelineExposure.drawing(
      frameId ?? this.frameId!,
      length: nextLength,
      ghostOf: ghostOf,
      // Normalization clamps offsets to the (possibly new) length — a
      // shrink drops what it cut off.
      breakdownMarks: _normalizedCells(
        breakdownMarks ?? this.breakdownMarks,
        nextLength,
        firstCell: _firstDotCell,
      ),
      markers: _normalizedCells(
        markers ?? this.markers,
        nextLength,
        firstCell: _firstMarkerCell,
      ),
      mirrorMarkers: _normalizedMirrors(
        mirrorMarkers ?? this.mirrorMarkers,
        nextLength,
      ),
      memo: memo == null ? this.memo : memo(),
      instruction: instruction == null ? this.instruction : instruction(),
      startEdge: startEdge ?? this.startEdge,
      endEdge: endEdge ?? this.endEdge,
    );
  }

  /// This block [length] long, each dot and marker as far from its END as
  /// it stood — and one the head passes, gone ([_cellsPastCut]). So they
  /// ride the tail edge and stand where they are under the lead edge, the
  /// same answer for whichever of them moved the length.
  ///
  /// 🗣️F-519 (유저 2026-10-31): 「프레임 블록에 붙이는 중간나누기마크, 지금
  /// 앞엣지를 움직일때 같이움직이는데. 이게아니라 뒤엣지 움직일때
  /// 같이움직이도록」 — and I-186 (12-01) puts the markers under the same rule:
  /// 「엣지 뒤쪽 따라서 움직인다던가 하는 그 규칙」. ↩️[copyWith]'s length keeps
  /// each one's offset from the HEAD, which rode them on the lead edge — and
  /// it still does, for a block cut in two, whose cells stay where they are.
  TimelineExposure atLengthKeepingCellsToItsEnd(int length) => copyWith(
    length: length,
    breakdownMarks: marksPastCut(breakdownMarks, this.length! - length),
    markers: _cellsPastCut(
      markers,
      this.length! - length,
      firstCell: _firstMarkerCell,
    ),
    mirrorMarkers: {
      for (final MapEntry(key: cel, value: markers) in mirrorMarkers.entries)
        cel: _cellsPastCut(
          markers,
          this.length! - length,
          firstCell: _firstMarkerCell,
        ),
    },
  );

  /// This block on [frameId], its [mirrorMarkers] each under the cel
  /// [renamed] names its row's — and one it names none for gone: the copy
  /// took no row that shows it.
  TimelineExposure withFramesRenamed(
    FrameId frameId,
    Map<FrameId, FrameId> renamed,
  ) => copyWith(
    frameId: frameId,
    mirrorMarkers: {
      for (final MapEntry(key: cel, value: markers) in mirrorMarkers.entries)
        ?renamed[cel]: markers,
    },
  );

  /// This entry with [mark] on [side].
  TimelineExposure withEdgeMark(
    TimelineRunEdgeSide side,
    TimelineRunEdgeMark mark,
  ) => side == TimelineRunEdgeSide.start
      ? copyWith(startEdge: mark)
      : copyWith(endEdge: mark);

  Map<String, dynamic> toJson() => {
    'type': type.toJson(),
    if (frameId != null) 'frameId': frameId!.toJson(),
    if (length != null) 'length': length,
    if (ghostOf != null) 'ghostOf': ghostOf!.toJson(),
    for (final mark in InbetweenMark.values)
      if (_offsetsWearing(mark) case final offsets when offsets.isNotEmpty)
        _breakdownKey(mark): offsets,
    if (markers.isNotEmpty)
      'markers': [
        for (final MapEntry(key: offset, value: marker) in markers.entries)
          {'at': offset, ...marker.toJson()},
      ],
    if (mirrorMarkers.isNotEmpty)
      'mirrorMarkers': [
        for (final MapEntry(key: cel, value: markers) in mirrorMarkers.entries)
          {
            'cel': cel.toJson(),
            'markers': [
              for (final MapEntry(key: offset, value: marker)
                  in markers.entries)
                {'at': offset, ...marker.toJson()},
            ],
          },
      ],
    if (memo != null && !memo!.isEmpty) 'memo': memo!.toJson(),
    if (instruction != null) 'instruction': instruction!.toJson(),
    if (!startEdge.isNone) 'startEdge': startEdge.toJson(),
    if (!endEdge.isNone) 'endEdge': endEdge.toJson(),
  };

  factory TimelineExposure.fromJson(Map<String, dynamic> json) {
    // A drawing is the one kind of entry: anything else is refused here.
    TimelineExposureType.fromJson(json['type']);
    final frameIdJson = json['frameId'];
    final length = json['length'];
    if (frameIdJson == null || length is! int || length < 1) {
      throw const FormatException(
        'Drawing timeline entry requires frameId and a positive length.',
      );
    }
    return TimelineExposure.drawing(
      FrameId.fromJson(frameIdJson as Map<String, dynamic>),
      length: length,
      ghostOf: TimelineRunEdgeGhost.fromJsonOrNull(json['ghostOf']),
      breakdownMarks: _normalizedCells(
        breakdownMarksFromJson(json),
        length,
        firstCell: _firstDotCell,
      ),
      markers: _normalizedCells(
        markersFromJson(json),
        length,
        firstCell: _firstMarkerCell,
      ),
      mirrorMarkers: _normalizedMirrors(mirrorMarkersFromJson(json), length),
      memo: json['memo'] == null
          ? null
          : ExposureMemo.fromJson(json['memo'] as Map<String, dynamic>),
      instruction: json['instruction'] == null
          ? null
          : ExposureInstruction.fromJson(
              json['instruction'] as Map<String, dynamic>,
            ),
      startEdge: TimelineRunEdgeMark.fromJsonOrNone(json['startEdge']),
      endEdge: TimelineRunEdgeMark.fromJsonOrNone(json['endEdge']),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TimelineExposure &&
          other.type == type &&
          other.frameId == frameId &&
          other.length == length &&
          other.ghostOf == ghostOf &&
          other.memo == memo &&
          other.instruction == instruction &&
          other.startEdge == startEdge &&
          other.endEdge == endEdge &&
          mapEquals(other.breakdownMarks, breakdownMarks) &&
          mapEquals(other.markers, markers) &&
          _sameMirrors(other.mirrorMarkers, mirrorMarkers);

  @override
  int get hashCode => Object.hash(
    type,
    frameId,
    length,
    ghostOf,
    Object.hashAllUnordered([
      for (final MapEntry(:key, :value) in breakdownMarks.entries)
        Object.hash(key, value),
    ]),
    Object.hashAllUnordered([
      for (final MapEntry(:key, :value) in markers.entries)
        Object.hash(key, value),
    ]),
    Object.hashAllUnordered([
      for (final MapEntry(key: cel, value: markers) in mirrorMarkers.entries)
        Object.hash(
          cel,
          Object.hashAllUnordered([
            for (final MapEntry(:key, :value) in markers.entries)
              Object.hash(key, value),
          ]),
        ),
    ]),
    memo,
    instruction,
    startEdge,
    endEdge,
  );

  @override
  String toString() =>
      'TimelineExposure(type: $type, frameId: $frameId, length: $length'
      '${ghostOf == null ? '' : ', $ghostOf'}'
      '${breakdownMarks.isEmpty ? '' : ', breakdown: $breakdownMarks'}'
      '${markers.isEmpty ? '' : ', markers: $markers'}'
      '${mirrorMarkers.isEmpty ? '' : ', mirrors: $mirrorMarkers'}'
      '${memo == null ? '' : ', memo: $memo'}'
      '${instruction == null ? '' : ', instruction: $instruction'}'
      '${startEdge.isNone ? '' : ', start: $startEdge'}'
      '${endEdge.isNone ? '' : ', end: $endEdge'})';
}
