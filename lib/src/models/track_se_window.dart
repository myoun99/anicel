import 'dart:math' as math;

import 'camera_instruction.dart' show InstructionEvent;
import 'frame_id.dart';
import 'layer.dart';
import 'timeline_coverage.dart';
import 'timeline_exposure.dart';
import 'layer_effect.dart';
import 'property_track.dart';
import 'property_track_cut.dart'
    show
        LaneValues,
        colourValues,
        drawnValues,
        flagValues,
        numberValues,
        placeValues,
        sameNumber,
        scaleValues,
        trackKeptWithin;
import 'se_name_tag.dart';
import 'se_take_placement.dart' show seRowClearedOver;
import 'timeline_repeat.dart' show ghostFreeTimeline, rederiveRunBehaviors;
import 'track.dart';
import 'transform_track.dart';

/// A cut-local DISPLAY window over a track-global SE layer.
///
/// Track SE timelines live on the track's global frame axis (sounds may
/// cross cut boundaries); the timeline panel renders one cut. The window
/// produces a read-only display clone whose timeline is rebased to the
/// cut's local frames:
///
/// - The window is OPEN-ENDED on the right (SE globalization): every
///   entry at or after the cut start rides, rebased — scroll the ruler
///   past the cut end and the NEXT cuts' sounds are simply there, on the
///   endless runway, editable like any other block. The `~` continuation
///   mark keeps saying exactly "this block crosses the current cut's
///   end" — pure display, not a clip.
/// - Entries keep their TRUE length — a block may extend past the cut
///   end (the cut-cross case).
/// - The LEFT side stays a wall: the cut-local axis cannot go below 0,
///   so entries starting before the cut appear only as the synthesized
///   spill-in entry at local 0 carrying the remaining length. It is
///   display-only: edits must convert through [toGlobalFrame] and
///   operate on the GLOBAL layer (the clone is never written back), and
///   a start-edge grab on the spill entry is rejected — its real start
///   lives in an earlier cut.
///
/// All local↔global conversion lives HERE; nothing else adds cut starts.
class TrackSeWindow {
  const TrackSeWindow({
    required this.cutStartFrame,
    required this.cutDurationFrames,
  });

  final int cutStartFrame;
  final int cutDurationFrames;

  int get cutEndFrameExclusive => cutStartFrame + cutDurationFrames;

  int toGlobalFrame(int localFrame) => localFrame + cutStartFrame;

  int toLocalFrame(int globalFrame) => globalFrame - cutStartFrame;

  /// The global block covering the window's first frame from BEFORE it
  /// (a sound spilling in from an earlier cut), or null.
  TimelineDrawingBlock? spillInBlock(Layer globalLayer) {
    final covering = coveringDrawingBlockAt(
      globalLayer.timeline,
      cutStartFrame,
    );
    if (covering == null || covering.startIndex >= cutStartFrame) {
      return null;
    }
    return covering;
  }

  /// How far into the spill-in block — and the sound it carries — the
  /// window's first frame already is, or null when nothing spills in.
  ///
  /// 🚨F-113 (2026-09-15): the display clone restarts that block at local 0,
  /// so nothing read off the clone alone can know this — its waveform was
  /// drawn from the file's first frame while the storyboard and playback,
  /// which read the track's own row, placed the sound right.
  int? spillInLeadFrames(Layer globalLayer) {
    final spill = spillInBlock(globalLayer);
    return spill == null ? null : cutStartFrame - spill.startIndex;
  }

  /// Whether the display block starting at [localBlockStart] is the
  /// synthesized spill-in entry (whose start edge is not editable here).
  bool isSpillInStart(Layer globalLayer, int localBlockStart) =>
      localBlockStart == 0 && spillInBlock(globalLayer) != null;

  /// The global block a display block at [localBlockStart] represents:
  /// the spill-in entry maps to the covering block from the earlier cut,
  /// everything else to the entry at the converted global frame.
  int globalBlockStartFor(Layer globalLayer, int localBlockStart) {
    final spill = spillInBlock(globalLayer);
    if (localBlockStart == 0 && spill != null) {
      return spill.startIndex;
    }
    return toGlobalFrame(localBlockStart);
  }

  /// The cut-local display clone. The transform track, the effect chain and
  /// the name tag's keys are REBASED onto the local axis (R5 #8) rather than
  /// stripped: their keys are global, so showing them raw would draw
  /// diamonds at wrong local frames — but dropping them left the row with
  /// lanes nothing could key, which is the bug the user reported.
  ///
  /// 🚨★★★The clone is what the cut's RAIL shows — the keys INSIDE the cut —
  /// and nothing more (F-102, 2026-09-15). A key an earlier cut made has no
  /// frame here (a key index is never negative: `nonNegativeIndexedCopy`),
  /// yet it still holds the value into this cut. So a VALUE is never read
  /// off this clone: it is read off the track's row at the global frame
  /// (`LaneVerbs.laneValueSourceAt`). Reading it here is why cut 2 showed
  /// S1's position at its default — 유저 「컷1에서 se의 트랜스폼으로 포지션
  /// 조정했는데, 그게 다른 컷2에서 값이 안바뀌어 있고 초기값인 상태로 보임」.
  ///
  /// ⛔THE TRIP BACK OUT IS GONE (F-102). `globalTransformTrack`,
  /// `globalEffects` and `globalSeNameTagTrack` put an edit made against this
  /// clone back through the window, and the keys the clone had dropped never
  /// came back: keying S1 in cut 2 erased the key cut 1 made. Every edit
  /// writes the row the project holds, at the frame on its own axis
  /// (`LaneVerbs.laneVerbLayerFor`) — the clone is never written back, which
  /// is what this class always said.
  ///
  /// Open-ended on the right (SE globalization): keys at or beyond the
  /// cut end ride too, so the runway shows the neighbours' sounds. The
  /// degenerate no-cut window (duration 0) shows nothing — without a cut
  /// there is no local axis to rebase onto.
  Layer displayLayer(Layer globalLayer) {
    final local = <int, TimelineExposure>{};
    if (cutDurationFrames > 0) {
      globalLayer.timeline.forEach((key, exposure) {
        if (key >= cutStartFrame) {
          local[toLocalFrame(key)] = exposure;
        }
      });
      final spill = spillInBlock(globalLayer);
      if (spill != null) {
        local[0] = TimelineExposure.drawing(
          spill.frameId,
          length: spill.endIndexExclusive - cutStartFrame,
        );
      }
    }
    final rebased = globalLayer.copyWith(timeline: local);
    return cutStartFrame == 0 ? rebased : _lanesTaken(rebased, _shifted);
  }

  /// [globalLayer] CUT OUT to this window — a row of its own whose frame 0
  /// is the window's first, CLOSED at both ends (I-227, a track's rows
  /// split out to a project of their own, 유저 2026-12-16: 「대상 컷을 새
  /// 프로젝트로 분리함」).
  ///
  /// 🗣️I-227-Q5 (→ b): 「창 끝에서 자름」. Unlike [displayLayer] nothing
  /// runs past either end: a sound the window's ends cut keeps the part
  /// inside, as a take landing there would clear it ([seRowClearedOver] —
  /// the head's sound playing from where the window's first frame heard
  /// it), and every lane keeps the keys inside, the edges keyed at what
  /// they showed ([trackKeptWithin]). A frame of the window plays and shows
  /// what it did on the track.
  ///
  /// Its run edges' ghosts are left out ([ghostFreeTimeline]): they are
  /// derived again where it lands (`rederiveRunBehaviors`). [newFrameId]
  /// mints an instance for a part of a sound shared with another block.
  Layer cutOut(Layer globalLayer, {required FrameId Function() newFrameId}) {
    final authored = globalLayer.copyWith(
      timeline: ghostFreeTimeline(globalLayer),
    );
    final reach = authored.timeline.entries.fold(
      cutEndFrameExclusive,
      (far, entry) => math.max(far, entry.key + (entry.value.length ?? 1)),
    );
    var kept = reach > cutEndFrameExclusive
        ? seRowClearedOver(
            authored,
            start: cutEndFrameExclusive,
            end: reach,
            newFrameId: newFrameId,
          )
        : authored;
    if (cutStartFrame > 0) {
      kept = seRowClearedOver(
        kept,
        start: 0,
        end: cutStartFrame,
        newFrameId: newFrameId,
      );
    }
    return _lanesTaken(
      kept.copyWith(
        timeline: {
          for (final MapEntry(key: frame, value: exposure)
              in kept.timeline.entries)
            if (_holds(frame)) toLocalFrame(frame): exposure,
        },
      ),
      _keptWithin,
    );
  }

  /// [source]'s OWN rows cut out to this window and laid on [into]: its SE
  /// rows ([cutOut]) — their ghosts derived again for a cut drawn for
  /// [drawnFrameCount] frames, as an edit of them derives them — its
  /// transitions ([cutOutSpans]) on [into]'s transition row, and its chain
  /// ([cutOutEffects]), worn with [source]'s fx master and V row twirls
  /// (I-227, a track's rows split out with its cuts).
  ///
  /// ⚠️Mine (저장 2026-12-16, card I-227): the switch and the twirls come as
  /// [source] wears them — the rows are its rows, and nobody said otherwise.
  Track trackCutOut(
    Track source, {
    required Track into,
    required int drawnFrameCount,
    required FrameId Function() newFrameId,
  }) => into.copyWith(
    seLayers: [
      for (final row in source.seLayers)
        rederiveRunBehaviors(
          cutOut(row, newFrameId: newFrameId),
          drawnFrameCount: drawnFrameCount,
        ),
    ],
    transitionLayer: into.transitionLayer.copyWith(
      instructions: cutOutSpans(source.transitionLayer.instructions),
    ),
    effects: cutOutEffects(source.effects),
    fxEnabled: source.fxEnabled,
    lanesExpanded: source.lanesExpanded,
    expandedLaneGroups: source.expandedLaneGroups,
  );

  /// [effects] — a track's, on its global axis — cut out to this window as
  /// a row's are ([cutOut]).
  List<LayerEffect> cutOutEffects(List<LayerEffect> effects) =>
      _effectsTaken(effects, _keptWithin);

  /// The spans of [spans] — a track transition row's, on its global axis
  /// (`Track.transitionLayer`) — that stand wholly in this window, on its
  /// frames ([cutOut]).
  ///
  /// ⚠️Mine (저장 2026-12-16, card I-227): a span the window's ends cut is
  /// left out. The window is a cut's media range (`cutMediaRange`), so an
  /// O.L or a fade of its own never crosses it; what does is a neighbour's
  /// fade refused for crossing (D26), which fires for no cut it lands with.
  Map<int, InstructionEvent> cutOutSpans(Map<int, InstructionEvent> spans) => {
    for (final MapEntry(key: start, value: span) in spans.entries)
      if (_holds(start) && start + span.length <= cutEndFrameExclusive)
        toLocalFrame(start): span,
  };

  /// Whether [globalFrame] is one of the window's.
  bool _holds(int globalFrame) =>
      globalFrame >= cutStartFrame && globalFrame < cutEndFrameExclusive;

  /// ONE lane's keys moved onto the local axis — the primitive every rebase
  /// is made of.
  ///
  /// Keys landing BEFORE local 0 are dropped: they belong to an earlier cut
  /// and have no frame on this rail. The value such a key holds into the cut
  /// is read off the track's row, never off this clone — see [displayLayer].
  ///
  /// The lane's expression goes with it, the keys of its numbers moved as
  /// its own, and is asked what it was asked of the frames it had.
  PropertyTrack<T> _shift<T>(PropertyTrack<T> lane) => lane
      .withKeys({
        for (final entry in lane.keys.entries)
          if (entry.key >= cutStartFrame) toLocalFrame(entry.key): entry.value,
      })
      .withExpression(
        lane.expression
            ?.withEachNumber(_shift)
            .copyWith(
              footing: () =>
                  lane.expression?.footing?.from(cutStartFrame),
            ),
      );

  /// [_shift] as a [_LaneTaken] — the display clone's.
  PropertyTrack<T> _shifted<T>(PropertyTrack<T> lane, LaneValues<T> _) =>
      _shift(lane);

  /// One lane kept within the window and moved onto its frames — the cut
  /// out's ([cutOut]).
  PropertyTrack<T> _keptWithin<T>(
    PropertyTrack<T> lane,
    LaneValues<T> values,
  ) => _shift(
    trackKeptWithin(
      lane,
      window: (start: cutStartFrame, end: cutEndFrameExclusive),
      values: values,
    ),
  );

  /// Every keyed lane of [row] — its transform's, its effects', its name
  /// tag's, its sound's volume and pan (I-140 · Q7; its total is one value
  /// and has no frame) — as [lane] takes it. The one walk both the display
  /// clone ([displayLayer]) and the cut out ([cutOut]) take.
  static Layer _lanesTaken(Layer row, _LaneTaken lane) => row.copyWith(
    transformTrack: _transformTaken(row.transformTrack, lane),
    effects: _effectsTaken(row.effects, lane),
    seNameTag: switch (row.seNameTag) {
      final tag? when tag.track != null => tag.copyWith(
        track: _nameTagTaken(tag.track!, lane),
      ),
      final tag => tag,
    },
    seSound: switch (row.seSound) {
      final sound when !sound.isKeyed && !sound.isPanKeyed => sound,
      final sound => sound.copyWith(
        volume: _taken(sound.volume, numberValues, lane),
        pan: _taken(sound.pan, numberValues, lane),
      ),
    },
  );

  /// [keys] as [lane] takes them — a lane nothing goes by stays as it is.
  static PropertyTrack<T> _taken<T>(
    PropertyTrack<T> keys,
    LaneValues<T> values,
    _LaneTaken lane,
  ) => keys.goesInTime ? lane(keys, values) : keys;

  static SeNameTagTrack _nameTagTaken(SeNameTagTrack track, _LaneTaken lane) =>
      SeNameTagTrack(
        fontSize: _taken(track.fontSize, numberValues, lane),
        letterSpacing: _taken(track.letterSpacing, numberValues, lane),
        bold: _taken(track.bold, flagValues, lane),
        italic: _taken(track.italic, flagValues, lane),
        underline: _taken(track.underline, flagValues, lane),
        strikethrough: _taken(track.strikethrough, flagValues, lane),
        nameInk: _taken(track.nameInk, colourValues, lane),
        boxColor: _taken(track.boxColor, colourValues, lane),
        lineInk: _taken(track.lineInk, colourValues, lane),
        showLine: _taken(track.showLine, flagValues, lane),
      );

  static TransformTrack _transformTaken(
    TransformTrack track,
    _LaneTaken lane,
  ) => track.copyWith(
    anchorPoint: _taken(track.anchorPoint, placeValues, lane),
    position: _taken(track.position, placeValues, lane),
    positionX: switch (track.halves) {
      final halves? => _taken(halves.x, numberValues, lane),
      null => null,
    },
    positionY: switch (track.halves) {
      final halves? => _taken(halves.y, numberValues, lane),
      null => null,
    },
    scale: _taken(track.scale, scaleValues, lane),
    rotation: _taken(track.rotation, numberValues, lane),
    opacity: _taken(track.opacity, numberValues, lane),
  );

  static List<LayerEffect> _effectsTaken(
    List<LayerEffect> effects,
    _LaneTaken lane,
  ) {
    if (effects.isEmpty) {
      return effects;
    }
    return [
      for (final effect in effects)
        effect.copyWith(
          parameters: {
            for (final MapEntry(key: id, value: parameter)
                in effect.parameters.entries)
              id: parameter.copyWith(
                track: _taken(
                  parameter.track,
                  // A parameter its effect does not declare is read by
                  // nothing (`sampleLayerEffectAt` walks the declared
                  // ones): its keys walk as a number's.
                  (
                    space: effect.specOf(id)?.keySpace ?? doubleKeySpace,
                    same: sameNumber,
                  ),
                  lane,
                ),
              ),
          },
          colors: {
            for (final MapEntry(key: id, value: keys) in effect.colors.entries)
              id: _taken(keys, colourValues, lane),
          },
          points: {
            for (final MapEntry(key: id, value: track)
                in effect.points.entries)
              id: _transformTaken(track, lane),
          },
          handDrawn: {
            for (final MapEntry(key: id, value: keys)
                in effect.handDrawn.entries)
              id: _taken(keys, drawnValues, lane),
          },
          stand: _transformTaken(effect.stand, lane),
        ),
    ];
  }
}

/// One lane's keys as a window takes them ([TrackSeWindow._lanesTaken]),
/// what its values are told.
typedef _LaneTaken =
    PropertyTrack<T> Function<T>(PropertyTrack<T> keys, LaneValues<T> values);

/// Whether a sound of [window] — a cut's display clone of an SE row —
/// starts before [frame] and runs past it: the crossing the cut marks with
/// its `~` at the cut's end (UI-R7 #6). An edge's ghost is no sound of its
/// own (the printed sheet's filter, #770). The timeline's rows and the
/// sheet ask this one question (F-358); ↩️each asked it its own way, the
/// rows over the ghosts too.
bool seSoundRunsPast(Layer window, int frame) {
  for (final MapEntry(key: start, value: exposure)
      in window.timeline.entries) {
    if (!exposure.ghost &&
        start < frame &&
        start + (exposure.length ?? 1) > frame) {
      return true;
    }
  }
  return false;
}

/// [layer] with every exposure STARTING at or past [endFrameExclusive]
/// dropped — the cut-scoped exports' clip on an open-ended display window
/// (a printed page is no runway). Blocks that start inside and RUN PAST
/// the end keep their true length: the sheet's `~` and the XDTS hold both
/// want the crossing shown, not cut off.
Layer clipLayerStartsBefore(Layer layer, int endFrameExclusive) =>
    layer.copyWith(
      timeline: {
        for (final entry in layer.timeline.entries)
          if (entry.key < endFrameExclusive) entry.key: entry.value,
      },
    );
