import 'dart:ui' show Offset;

import '../core/collection_equality.dart';
import '../models/canvas_size.dart';
import '../models/conte_group.dart' show storyboardLayerForCut;
import '../models/cut.dart';
import '../models/cut_id.dart';
import '../models/layer.dart';
import '../models/layer_effect.dart'
    show ResolvedLayerEffect, effectsOnTheClock, resolveLayerEffectsAt;
import '../models/project_frame_rate.dart';
import '../models/se_name_tag.dart';
import '../models/storyboard_coverage.dart' show storyboardCoverageCells;
import '../models/text_cel_style.dart';
import '../models/timeline_coverage.dart';
import '../models/track.dart';
import '../models/track_burn_in.dart';
import '../models/track_transform_lane_carrier.dart' show trackLaneCarrier;
import '../models/transform_pose.dart' show layerIdentityPose;
import 'cut_frame_composite_plan.dart'
    show layerOwnPlacementAt, resolveLayerEffectiveOpacityAt;
import 'layer_pose_matrix.dart' show LayerPlacement, placementOf;

/// PURE resolution of the on-canvas SE name tags for one (cut, frame) —
/// what the editing canvas, playback and export each draw over the
/// composited picture (R5b, §6-z15). Testable without a pixel. And of the V
/// row's burn-in, a tag of its own kind over them ([resolveBurnInAt]).
///
/// Track SE rows live on the track's GLOBAL frame axis, so the caller
/// hands in the track's rows plus the cut's global start; the conversion
/// happens here and nowhere else (the [TrackSeWindow] rule).
class ResolvedSeNameTag {
  const ResolvedSeNameTag({
    required this.layerId,
    required this.content,
    required this.widthBudget,
    required this.shot,
    this.inShot = const LayerPlacement.identity(),
    this.opacity = 1,
    this.effects = const [],
    this.line,
    this.delivery,
    this.heldBy = const Offset(0.5, 0.5),
  });

  /// The row the tag belongs to: an SE row (its eye is the display switch),
  /// or the V row, by its lane carrier.
  final String layerId;

  /// The point of its box that stands at [content]'s position, as shares of
  /// the box's width and height: a speaker's its middle, and the burn-in's
  /// its top right corner, so a longer cut name grows into the picture.
  final Offset heldBy;

  /// Where the SHOT — the frame the camera shows — lies on the canvas at
  /// this frame (`shotPlacement`).
  ///
  /// 🗣️I-67-Q1 (유저 2026-10-10: 「이름표를 카메라 화면 기준으로 읽는다」):
  /// the SE row's transform places the tag in the shot, so the camera's
  /// moves, zoom and turn leave it where it stands on screen. ↩️Canvas
  /// coordinates — a camera that panned away left its tags behind (I-67:
  /// 「카메라 움직이면 se블록의 이름표가 안보이게 된다」).
  final LayerPlacement shot;

  /// Where the row's transform lays the tag in the shot — its pose about
  /// its anchor point ([placementOf]), as a layer's lays its picture on the
  /// canvas. The identity for an unposed row.
  ///
  /// 🗣️F-387 (유저 2026-10-19): 「일반 그림 레이어에서는 트랜스폼fx의 헤더에
  /// 서면 변형도구 ui 그대로써서 회전같은거 가능한데 se의 트랜스폼fx는
  /// 그런게안됨 … 같은 fx인데 다른건 말이안됨」. ↩️The tag read its row's
  /// position alone, so the row's scale, turn and anchor lanes keyed values
  /// nothing drew.
  final LayerPlacement inShot;

  /// Where the tag's own space — the positions below — lies on the canvas:
  /// [inShot] in the [shot]. The painter and the canvas box both lay the
  /// tag through this, so neither can lay it elsewhere.
  LayerPlacement get placement => shot.compose(inShot);

  /// The row's effective opacity at this frame — what a layer's multiplies
  /// its picture by ([resolveLayerEffectiveOpacityAt]).
  ///
  /// The tag takes the row's opacity and effects but NOT its blend: it is
  /// drawn normal, whatever the row's blend. 🗣️F-387-Q5 (유저 2026-10-22:
  /// 「이름표는 블렌드 합성 필요없음. 그냥 일반. 노말블렌드면 됨. 아래 그림에
  /// 곱해서 보이게할 필요도 이유도 없음」). ↩️F-387 handed the tag the row's
  /// blend as well, so a multiply SE row multiplied its name into the picture
  /// under it — and an advanced blend needs that picture, which a tag drawn
  /// over the composite never holds.
  final double opacity;

  /// The row's effect chain at this frame ([resolveLayerEffectsAt]) — what
  /// a layer's picture takes before it is composited.
  ///
  /// 🗣️F-387 (유저 2026-10-19): 「다른것도 확인해서 통일」. ↩️The chain was
  /// sampled for the row's own picture, which an SE row never draws, and
  /// the tag painted after the composite took none of it: an SE row
  /// carried effects that changed nothing.
  final List<ResolvedLayerEffect> effects;

  /// The DIALOGUE run, or null when there is none to show.
  ///
  /// It carries NO usable position: where it sits depends on how wide the
  /// name box laid out, which is known only once the name is measured. The
  /// painter places it, off the box's right edge.
  final TextCelContent? line;

  /// The NAME run as a text block — the same [TextCelContent] the text
  /// layer speaks, so ONE painter draws both (ⓣ).
  ///
  /// Its position is the box's CENTRE ([heldBy]), not the text's top-left:
  /// the dialogue hangs off the box's right edge, so the box is the thing that
  /// has to stay put when the dialogue is turned off (R5 #7).
  final TextCelContent content;

  /// The width the tag may occupy before it shrinks to fit — the shot's
  /// width, so a long line stays inside the picture instead of running
  /// off it.
  final double widthBudget;

  /// The line's DELIVERY (I-20) — ON / OFF / MONO — set in the name's
  /// box, under the name; null for a line with no name.
  ///
  /// 🗣️유저 2026-09-30: 「해당 타입의 텍스트는 네임태그로서 화면에 보이게함」
  /// — so it wears the NAME's style, and like [line] it carries no usable
  /// position: the painter sets it under the name once the name is
  /// measured (I-173; ↩️「위치는 캐릭터 이름 박스 위 중앙정렬」 — a tag of
  /// its own, over the box). Every type shows here — ON included
  /// (「캔버스에는 표시」); only the sheets leave ON out.
  ///
  /// 🗣️I-173-Q4 (유저 2026-11-14): 「이름없는 대사는 타입도 안보이게」.
  /// ↩️A line with no name showed its delivery alone, over where the name
  /// would stand.
  final TextCelContent? delivery;

  /// This tag as it stands in its SHOT — [shot] the identity, so [placement]
  /// is [inShot]: what the shot's own picture of its tags lays
  /// (`FrameGhosts.nameTags`), keyed by tags a camera's move leaves as
  /// they were.
  ResolvedSeNameTag get inItsShot => ResolvedSeNameTag(
    layerId: layerId,
    content: content,
    widthBudget: widthBudget,
    shot: const LayerPlacement.identity(),
    inShot: inShot,
    opacity: opacity,
    effects: effects,
    line: line,
    delivery: delivery,
    heldBy: heldBy,
  );

  /// By value: a frame's picture is keyed by the tags it lays
  /// (`SeNameTagRowSignature`), and a key that misses an input merges two
  /// pictures into one.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ResolvedSeNameTag &&
          other.layerId == layerId &&
          other.content == content &&
          other.line == line &&
          other.delivery == delivery &&
          other.heldBy == heldBy &&
          other.widthBudget == widthBudget &&
          other.shot == shot &&
          other.inShot == inShot &&
          other.opacity == opacity &&
          listEquals(other.effects, effects);

  @override
  int get hashCode => Object.hash(
    layerId,
    content,
    line,
    delivery,
    heldBy,
    widthBudget,
    shot,
    inShot,
    opacity,
    Object.hashAll(effects),
  );
}

/// The tags visible at the TRACK's frame [shown] — the axis the rows
/// are keyed on — in the rows' own order (first row drawn first).
///
/// A row contributes nothing when its eye or its name tag fx is off, when
/// no SE block covers the frame, or when the covering block carries no
/// writing at all — an empty red box would say less than nothing.
///
/// ↩️It took a cut's start and a frame of the cut and added the two. Where
/// a cut's own frames stand on the track is not this function's to know —
/// they begin before the cut's place in a cut an O.L arrives into
/// (`TrackFrameAxis`), and the sum put every tag of such a cut that margin
/// early (I-73-ol-index-space).
List<ResolvedSeNameTag> resolveSeNameTagsAt({
  required List<Layer> trackSeLayers,

  /// The TRACK frame shown, and the cut whose picture the tags stand over
  /// there — each line says its delivery in it (F-386), the O.L margins'
  /// heard speaker included. The frame comes at the project's rate, which a
  /// tag's effects that run on by themselves run by ([effectsOnTheClock]).
  required ({int globalFrame, ProjectFrameRate rate, CutId cutId}) shown,
  required CanvasSize cameraFrame,

  /// Where the shot lies on the canvas at this frame
  /// ([ResolvedSeNameTag.shot]).
  required LayerPlacement shot,
}) {
  final (:globalFrame, :rate, :cutId) = shown;
  if (globalFrame < 0) {
    return const [];
  }
  final tags = <ResolvedSeNameTag>[];
  for (var rowIndex = 0; rowIndex < trackSeLayers.length; rowIndex += 1) {
    final layer = trackSeLayers[rowIndex];
    // 🗣️Q5 (유저 2026-11-17, audio-fx-grows-like-the-pros): 「이름표 전체를
    // 끈다」 — the name tag fx's switch takes the whole tag off, as any fx
    // switched off is gone. Its switch is the row's transform switch: Q3
    // folded the transform fx into the name tag fx, so the one fx keeps
    // the one switch (a field of the tag's own beside it would leave the
    // old switch a state no button reaches, freezing a pose).
    if (!layer.isVisible || !layer.transformEnabled) {
      continue;
    }
    final covering = coveringDrawingBlockAt(layer.timeline, globalFrame);
    if (covering == null) {
      continue;
    }
    final frame = layer.frames
        .where((frame) => frame.id == covering.frameId)
        .firstOrNull;
    if (frame == null) {
      continue;
    }
    // R5 #7: resolved at the GLOBAL frame, because the tag's keys live on
    // the track-owned SE layer like every other property of that row.
    final tag = layer.seNameTag?.resolveAt(globalFrame);
    final name = frame.seName?.trim() ?? '';
    final dialogue = frame.name?.trim() ?? '';
    final showsLine = (tag?.showLine ?? true) && dialogue.isNotEmpty;
    if (name.isEmpty && !showsLine) {
      continue;
    }
    // R5 #7: the tag has NO position of its own — the SE row's TRANSFORM is
    // where it sits (user, 2026-08-09). The tag is the row's picture, drawn
    // at the SHOT's centre — where an unposed row's anchor and position
    // both stand — and the row's pose lays it, exactly as a layer's lays
    // its artwork: in the shot (I-67-Q1). ↩️The canvas centre.
    final rest = layerIdentityPose(cameraFrame).center;
    final anchor = Offset(rest.x, rest.y);
    final nameStyle = tag?.style ?? SeNameTag.defaultStyle;
    tags.add(
      ResolvedSeNameTag(
        layerId: layer.id.value,
        widthBudget: seNameTagWidthBudget(cameraFrame),
        shot: shot,
        inShot: _tagInShot(layer, globalFrame, cameraFrame: cameraFrame),
        opacity: resolveLayerEffectiveOpacityAt(
          layer: layer,
          frameIndex: globalFrame,
        ),
        effects: effectsOnTheClock(
          resolveLayerEffectsAt(
            effects: layer.effects,
            frameIndex: globalFrame,
            blocks: layer.fxBlocks,
            worn: (owner: layer.id, wearer: layer.id),
          ),
          rate,
        ),
        content: TextCelContent(
          text: name,
          style: nameStyle,
          position: anchor,
        ),
        delivery: name.isEmpty
            ? null
            : TextCelContent(
                text: frame.seTypes.inCut(cutId).label,
                style: nameStyle,
                position: anchor,
              ),
        line: showsLine
            ? TextCelContent(
                text: dialogue,
                style: tag?.lineStyle ?? SeNameTag.defaultLineStyle,
                position: anchor,
              )
            : null,
      ),
    );
  }
  return tags;
}

/// Where [layer]'s transform lays its tag in the shot at the track's frame
/// [globalFrame] ([ResolvedSeNameTag.inShot]).
LayerPlacement _tagInShot(
  Layer layer,
  int globalFrame, {
  required CanvasSize cameraFrame,
}) {
  final space = layer.kind.poseSpace(shot: cameraFrame)!;
  final own = layerOwnPlacementAt(
    carrier: layer,
    space: space,
    frameIndex: globalFrame,
  );
  return own == null
      ? const LayerPlacement.identity()
      : placementOf(own, space);
}

/// When a burn-in is read: [intoFilm] frames into the film, which is
/// [intoCut] into [cut] — the cut whose place on the track holds that frame
/// — at [framesPerSecond] as they are counted.
typedef BurnInMoment = ({
  Cut cut,
  int intoCut,
  int intoFilm,
  int framesPerSecond,
});

/// [track]'s burn-in ([TrackBurnIn]) [at] a moment; null while it is off, by
/// its own switch or the row's.
///
/// It takes none of the row's effects: those filter the cut's picture,
/// which this is written over — as an S row's own do its tag.
ResolvedSeNameTag? resolveBurnInAt(
  Track track,
  BurnInMoment at, {
  required CanvasSize cameraFrame,
  required LayerPlacement shot,
}) {
  if (!track.burnsIn) {
    return null;
  }
  final row = trackLaneCarrier(track);
  final frame = at.intoFilm;
  final margin = cameraFrame.height * _burnInMargin;
  return ResolvedSeNameTag(
    layerId: row.id.value,
    widthBudget: seNameTagWidthBudget(cameraFrame),
    shot: shot,
    inShot: _tagInShot(row, frame, cameraFrame: cameraFrame),
    opacity: resolveLayerEffectiveOpacityAt(layer: row, frameIndex: frame),
    content: TextCelContent(
      text: burnInText(at),
      style: track.burnIn.tag.resolveAt(frame).style,
      position: Offset(cameraFrame.width - margin, margin),
    ),
    heldBy: const Offset(1, 0),
  );
}

/// How far the burn-in stands off the shot's top and right, as a share of
/// its height. ⚠️Mine.
const double _burnInMargin = 0.03;

/// What the burn-in says [at] a moment: the cut and its panel there, the
/// time in the cut, and the time in the film.
///
/// The panel is the conte's, counted within the cut from 1 — a cut with no
/// conte is one panel, as its page is ([storyboardCoverageCells]).
String burnInText(BurnInMoment at) {
  final (:cut, :intoCut, :intoFilm, :framesPerSecond) = at;
  final panel = storyboardCoverageCells(
    timeline: storyboardLayerForCut(cut)?.timeline,
    cutDuration: cut.duration,
  ).indexWhere((cell) => cell.covers(intoCut));
  return [
    burnInPlaceLine(cut.name, panel + 1),
    burnInClock(intoCut, framesPerSecond),
    burnInClock(intoFilm, framesPerSecond),
  ].join('\n');
}
