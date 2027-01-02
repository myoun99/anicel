/// PURE construction of the project a CLIP STUDIO PAINT file opens as. The
/// door reads the bytes and bakes the pictures; this decides SHAPE, so every
/// rule below is testable on a document a test builds — the split
/// `planTvpImport` and `planPsdExpansion` use.
///
/// The shape is the user's (보드 `csp-clip-import-analysis`, 10-07 「상담
/// 끝」, and 「클튜랑 같게하자」 — structure and look as the file opens in
/// CLIP STUDIO):
///
/// * **Every timeline a cut, all of them 겸용 cuts** (Q4: 「전부 겸용컷으로
///   들여옴 … 클튜는 레이어랑 타임라인이랑 나뉘어있어서 … 겸용컷이랑 완벽히
///   동일한 상태」): one bank per row shared by every cut, the timing each
///   cut's own — the state `CreateLinkedCutCommand` leaves.
/// * **Folders outside the cels are folder rows, structure as it is** (Q6):
///   nesting, name, eye, opacity, blend, and the fold (Q3: 「접힌 폴더는
///   접힌상태로 들여오도록. 이건 tvp든 뭐든 임포트할때의 기본」). A 2D camera
///   folder is one too, its transform moving what it holds as the camera
///   shows it, and every cut is shot through the still shooting frame
///   (유저 10-13: 「카메라폴더는 그냥 폴더에 트랜스폼 움직이는걸로」 —
///   [_CameraFolder]).
/// * **A layer a clip moves moves by its row's transform** — a folder, an
///   animation folder or a picture, keyed as CLIP STUDIO keys it (유저
///   10-14, test4: 「카메라 없이 레이어의 트랜스폼 키 움직임」 — [_OwnMove]).
/// * **An animation folder is a row of its cels**, one cel per CLIP STUDIO
///   cel, named as there.
/// * **The layers inside its cels come in one of two ways**
///   ([ClipCelLayersAs]), every one of them in both (Q3: 「모든 레이어를
///   가져오는게 목표」) — the file read once, and only where they land
///   another:
///   * **In rows** (유저 2026-12-31: 「이너레이어 안쓰는사람은 기존이랑 동작
///     전혀 다른게 없도록」): the animation folder is a folder row (Q7),
///     holding them all. The row of the cels is the BASE, holding the
///     top layer of every cel (Q2: 「맨 위 레이어가 기준」), and BELOW it
///     stand the attach rows the cels' other layers make, synced to it and
///     named `A-1`, `A-2` … as the app names them ([clipCelLines]) — the
///     hidden ones lined up the same way with their eyes off, in the
///     animation folder with the rest. ↩️Those stood in a folder of their
///     own, named in the program language — a folder the file never had
///     (유저 10-09: 「이 숨김이라는 폴더는 뭐지? … 레이어 구조든 폴더구조든
///     뭐든 최대한 구조적으론 원본 그대로를 원해」).
///     **The look is kept by baking** (Q5, answered twice — the second:
///     「그림에 구워 넣는다(행은 100%)」, 「그냥 불투명도 낮은건 그냥
///     낮은채로 구워버려서 더이상 진해지지 못하는거 받아들기게 … 최대한
///     보기 같은걸 원한다」): a cel's row stands at 100%, and every cel's
///     picture is baked at its own opacity — what CLIP STUDIO showed, and
///     no fainter cel can be made strong again by its row. ↩️The row first
///     took its strongest cel's opacity and baked the others by the
///     difference: the same first look, but a row that was not at 100%, and
///     a 10% rough that a row could raise. A folder's opacity and blend are
///     handed to each layer in it, and a clip is lost.
///   * **In the cel, as CLIP STUDIO's holds them** (유저 2026-12-29:
///     「이너레이어 구현되면 클튜 임포트도 이너레이어로 하면 되보이고. 그럼
///     이너레이어에도 폴더 존재할수있게하고?」): each layer and folder in the
///     order it stands, with its name, eye, opacity, blend, clip and colour
///     — and the cel laid as the layer or the folder that it is there
///     ([_CelsHoldingTheirs]). The row of the cels IS the animation folder,
///     standing as it does. ↩️It stood in a folder row here too, Q7's for
///     both ways (유저 2027-01-02: 「셀이 폴더안에 들어가는데, 이거는
///     어태치로 임포트할때 셀박스를 억지로 만들기위해 폴더를 만들었던거니까,
///     이너레이어로 임포트하면 … 폴더를 만들 이유가 없어졌어」).
/// * A layer outside the cels is an image row (「단일그림은 … 그에 대응하는
///   이미지레이어로」) — unless some timeline shows it on PART of a cut
///   only: then it is an animation row holding its one picture where it
///   shows, and nothing where it does not (Q8: 「일부 구간만 보이는 레이어만
///   애니메이션 레이어로」). The 겸용 cuts share the row, so a layer shown in
///   part on one timeline is that row on all of them. A cel placed on no
///   timeline is not imported (「임포트 안해도 상관없고」), and what there is
///   no place for is said, never dropped quietly — a kind of layer this app
///   does not carry in every decoder's one word ([unsupportedLayerKind]).
/// * **A text layer is a cel of the app's own texts** (F-370-Q3, 유저
///   10-17: 「이제 들인다(앱의 글자로)」), shown as CLIP STUDIO drew them until
///   one is edited ([clipCelTextsOf]).
/// * **A layer mask that is on is baked into its layer's picture**, by the
///   law Photoshop's is ([clipBakedMaskOf] — 보드 `the-clip-import-leaves-
///   masks-and-locks-unsaid`, 10-17); one no picture is baked through — a
///   folder's, a text layer's — is said, as a lock is: no row here has one.
library;

import 'dart:collection';
import 'dart:math' as math;

import '../../models/attached_layer_resolve.dart'
    show attachedLayerNameAmong, attachedMirrorCelId;
import '../../models/attached_mode.dart';
import '../../models/attached_placement.dart';
import '../../models/audio_clip.dart';
import '../../models/camera_pose.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_size.dart';
import '../../models/cel_layers.dart';
import '../../models/clip_import_settings.dart' show ClipCelLayersAs;
import '../../models/covering_image_normalize.dart';
import '../../models/cut.dart';
import '../../models/cut_camera.dart';
import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/import/import_warning.dart';
import '../../models/layer.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/layer_color.dart';
import '../../models/layer_folder.dart' show createFolderLayer;
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_link_registry.dart';
import '../../models/layer_section_defaults.dart'
    show instructionLayerIdForCut;
import '../../models/project_background.dart';
import '../../models/timeline_exposure.dart';
import '../../models/timeline_repeat.dart' show rederiveRunBehaviors;
import '../../models/track_id.dart';
import '../../models/transform_track.dart' show TransformPose, TransformTrack;
import '../editing/default_cut_helpers.dart';
import '../layer_pose_matrix.dart' show LayerPoseSample;
import 'camera_track.dart';
import 'clip_cel_lines.dart';
import 'clip_cel_raster.dart' show clipBakedMaskOf;
import 'clip_document.dart';
import 'clip_lettering.dart';
import 'clip_placement.dart';
import 'media_import_planner.dart' show ImportIdMint;

/// What a CLIP STUDIO composite number blends as here (memory
/// `csp-clip-format-notes` §4; 0 · 2 · 30 measured on the samples, 1 · 6 · 9 ·
/// 10 · 11 · 12 in 유저's `1017`, the rest the table of the `csp-format`
/// reader, read off a Clip Studio EX file of one layer per mode, and of
/// `clip_to_psd`, which agree). A number absent here arrives as normal and
/// said — the .tvpp and PSD law.
///
/// ↩️It stopped at MoArt's table, which has no linear burn, subtract, lights,
/// hard mix, darker / lighter colour, divide or 発光. The numbers do not
/// follow the menu, and the brush menu's (`sut_decoder.dart`) are another
/// list that does not line up with these.
const Map<int, LayerBlendMode> clipBlendModes = {
  0: LayerBlendMode.normal,
  1: LayerBlendMode.darken,
  2: LayerBlendMode.multiply,
  3: LayerBlendMode.colorBurn,
  4: LayerBlendMode.linearBurn,
  5: LayerBlendMode.subtract,
  6: LayerBlendMode.darkerColor,
  7: LayerBlendMode.lighten,
  8: LayerBlendMode.screen,
  9: LayerBlendMode.colorDodge,
  10: LayerBlendMode.glowDodge,
  11: LayerBlendMode.add,
  12: LayerBlendMode.glowAdd,
  13: LayerBlendMode.lighterColor,
  14: LayerBlendMode.overlay,
  15: LayerBlendMode.softLight,
  16: LayerBlendMode.hardLight,
  17: LayerBlendMode.vividLight,
  18: LayerBlendMode.linearLight,
  19: LayerBlendMode.pinLight,
  20: LayerBlendMode.hardMix,
  21: LayerBlendMode.difference,
  22: LayerBlendMode.exclusion,
  23: LayerBlendMode.hue,
  24: LayerBlendMode.saturation,
  25: LayerBlendMode.chroma,
  26: LayerBlendMode.luminosity,
  30: LayerBlendMode.passThrough,
  36: LayerBlendMode.divide,
};

/// The composite a CLIP STUDIO folder passes its layers through with.
const int _passThrough = 30;

/// `LayerOpacity` at 100%.
const double _fullOpacity = 256;

/// The project's paper [layer] stands for ([ClipImportPlan.paper]): its
/// colour at its opacity, absent while it is hidden — null for a layer
/// that is no paper, or a paper whose colour the file does not name.
ProjectBackground? _projectPaperOf(ClipLayer layer) {
  final colour = layer.mainColour;
  if (layer.kind != ClipLayerKind.paper || colour == null) {
    return null;
  }
  final alpha = (0xFF * layer.opacity / _fullOpacity).round().clamp(0, 0xFF);
  return ProjectBackground.color(
    (alpha << 24) | (colour & 0xFFFFFF),
    none: !layer.isShown,
  );
}

/// One picture of the file to bake into a cel.
final class ClipCelBake {
  const ClipCelBake({
    required this.cutId,
    required this.layerId,
    required this.picture,
    required this.source,
    required this.label,
    required this.alpha,
    this.texts = const [],
  });

  /// The picture's address — the CANONICAL member's, the first cut's row,
  /// which keys the one bank every 겸용 cut shares.
  final CutId cutId;
  final LayerId layerId;
  final PictureId picture;

  /// The layer whose picture this is — its render, or the original of a
  /// dropped picture, standing where it stands.
  final ClipLayer source;

  /// What a warning calls it where no row of the project holds its cel
  /// ([DrawingNotice]): the layer's name — or, for a layer inside a cel,
  /// whose own name has no row to stand on, its animation folder and cel
  /// (`A / 3`).
  final String label;

  /// What the picture's alpha is multiplied by: 1 for one laid in its row or
  /// its cel as it is there — and for one in a row across the cels
  /// ([ClipCelLayersAs.attachRows]) the layer's own opacity times its
  /// folders' in the cel, its row standing at 100% (Q5 — 「낮은채로
  /// 구워버려서」).
  final double alpha;

  /// A text layer's texts, set as the app's at [alpha] — what the picture is
  /// made of, the ones CLIP STUDIO drew of them to read. None for every
  /// other layer.
  final List<ClipCelText> texts;
}

/// The project a file opens as, before a pixel is read.
final class ClipImportPlan {
  const ClipImportPlan({
    required this.cuts,
    required this.links,
    required this.bakes,
    required this.fps,
    required this.warnings,
    this.notices = const [],
    this.paper,
  });

  /// One per timeline, in the file's order; one for a file with none.
  final List<Cut> cuts;

  /// What is said of a drawing of [cuts] — a text layer's setting the app
  /// cannot keep — by the place it lands at once the project stands
  /// (`ClipImportDoor`).
  final List<DrawingNotice> notices;

  /// One link group per row, across the cuts — none for a single cut.
  final LayerLinkRegistry links;
  final List<ClipCelBake> bakes;

  /// The first timeline's rate; null for a file with no timeline.
  final int? fps;
  final List<ImportWarning> warnings;

  /// The project's paper: the file's paper layer with nothing that comes
  /// in under it, by its colour, its eye and its opacity — null for a file
  /// with none, and the project it opens as has none (F-370-Q2).
  ///
  /// 🗣️F-370 (유저 2026-10-16, opening a .clip: 「못읽어오는게 너무 많고」)
  /// — and the paper was one the import could read: CLIP STUDIO's paper is
  /// the colour of the sheet, which is what the project's paper is, the
  /// plane under every row. ⛔A paper with a row under it, or in a folder,
  /// is not that plane: it covers what is under it, or takes its folder's
  /// look, and it is said as a kind not carried.
  final ProjectBackground? paper;
}

/// Plans the project [document] opens as.
///
/// [name] names the one cut of a file with no timeline. Link members carry
/// [trackId], the track the cuts land on. [soundPaths] is where each sound
/// the file holds was taken out to, by its [ClipSound.objectUuid] — the
/// file its SE rows play; a sound with none is said, not played.
/// [celLayers] is where the layers inside its cels come in.
ClipImportPlan planClipImport({
  required ClipDocument document,
  required ClipCelLayersAs celLayers,
  required String name,
  required TrackId trackId,
  required ImportIdMint mint,
  Map<String, String> soundPaths = const {},
}) {
  final warnings = <ImportWarning>[
    for (final detail in document.warnings)
      ImportWarning(
        'clipRead',
        'Part of the file could not be followed: {detail}',
        {'detail': detail},
      ),
    if (document.lightTablePictures case final count when count > 0)
      ImportWarning(
        'clipLightTable',
        'Reference pictures on the light table were not imported ({count}).',
        {'count': '$count'},
      ),
  ];
  final views = document.timelines.isEmpty
      ? [_CutView.still(name)]
      : [
          for (var i = 0; i < document.timelines.length; i += 1)
            _CutView.of(document.timelines[i], i),
        ];
  final cutIds = [for (final _ in views) mint.nextCutId()];
  final planner = _Planner(
    celLayers: celLayers,
    views: views,
    mint: mint,
    warnings: warnings,
    soundPaths: soundPaths,
    frameOrigin: switch (document.frame) {
      final frame? => CanvasPoint(
        x: frame.centerX - frame.width / 2,
        y: frame.centerY - frame.height / 2,
      ),
      null => CanvasPoint(x: 0, y: 0),
    },
    canvas: CanvasSize(width: document.width, height: document.height),
  )
    ..plan(document.root);
  final camera = _shootingCamera(document);
  final cuts = [
    for (var i = 0; i < views.length; i += 1)
      planner.cutIn(i, cutId: cutIds[i], camera: camera),
  ];
  final bakes = <ClipCelBake>[];
  final notices = <DrawingNotice>[];
  for (final bake in planner.bakes) {
    final layerId = bake.row.ids.first;
    final said = <ImportWarning>[];
    bakes.add(
      ClipCelBake(
        cutId: cutIds.first,
        layerId: layerId,
        picture: bake.picture,
        source: bake.source,
        label: bake.label,
        alpha: bake.alpha,
        texts: bake.source.kind == ClipLayerKind.lettering
            ? [
                for (final text in clipCelTextsOf(
                  bake.source,
                  resolution: document.resolution,
                  name: bake.label,
                  warnings: said,
                ))
                  clipCelTextAt(text, bake.alpha),
              ]
            : const [],
      ),
    );
    notices.addAll([
      for (final warning in said)
        DrawingNotice(
          layerId: layerId,
          frameId: bake.picture.cel,
          warning: warning,
        ),
    ]);
  }
  return ClipImportPlan(
    cuts: cuts,
    links: _linksOf(planner.rows, cutIds, trackId),
    bakes: bakes,
    fps: _fpsOf(document, warnings),
    warnings: warnings,
    notices: notices,
    paper: planner.paper,
  );
}

/// The project's rate: the first timeline's. CLIP STUDIO counts whole
/// frames per second (유저 10-06: 「클튜는 소수점 fps가 불가능해」); a
/// project has one rate, so timelines that differ are said.
int? _fpsOf(ClipDocument document, List<ImportWarning> warnings) {
  final timelines = document.timelines;
  if (timelines.isEmpty) {
    return null;
  }
  final fps = timelines.first.fps.round();
  if (timelines.any((timeline) => timeline.fps.round() != fps)) {
    warnings.add(
      ImportWarning(
        'clipFps',
        'The timelines run at different frame rates — the project takes '
        'the first one\'s, {fps} fps.',
        {'fps': '$fps'},
      ),
    );
  }
  return fps;
}

/// One link group per row across the cuts — and per camera row, as a 겸용
/// cut's camera is linked (F-84), and per direction row, as its is (F-744).
/// Nothing to link in a single cut.
///
/// ↩️The direction rows were left apart: a 겸용 cut made of one of the cuts
/// linked its own with that one's, and what was added there went to the new
/// cut and no longer to the others (2027-01-02).
LayerLinkRegistry _linksOf(
  List<_Row> rows,
  List<CutId> cutIds,
  TrackId trackId,
) {
  if (cutIds.length < 2) {
    return LayerLinkRegistry.empty;
  }
  final memberships = <List<LayerId>>[
    for (final row in rows) row.ids,
    [for (final cutId in cutIds) cameraLayerIdForCut(cutId)],
    [for (final cutId in cutIds) instructionLayerIdForCut(cutId)],
  ];
  return LayerLinkRegistry(
    groups: [
      for (var g = 0; g < memberships.length; g += 1)
        LayerLinkGroup(
          id: 'link-${g + 1}',
          members: [
            for (var i = 0; i < cutIds.length; i += 1)
              LayerLinkMember(
                trackId: trackId,
                cutId: cutIds[i],
                layerId: memberships[g][i],
              ),
          ],
        ),
    ],
  );
}

/// How the file's tracks show in one cut: a timeline, or — for a file with
/// none — everything, throughout.
final class _CutView {
  _CutView.of(ClipTimeline this.timeline, int index)
    : name = timeline.name.isEmpty ? '${index + 1}' : timeline.name,
      duration = math.max(1, timeline.end - timeline.start);

  _CutView.still(this.name) : timeline = null, duration = defaultCutDuration;

  final ClipTimeline? timeline;
  final String name;
  final int duration;

  /// Where the timeline's frame 0 of this cut stands.
  int get start => timeline?.start ?? 0;

  ClipTrack? trackOf(ClipLayer layer) => timeline?.tracks[layer.uuid];

  /// Where every one of [layers] shows, as cut frames. A track's clips are
  /// where its layer shows; a layer the timeline holds no track for is not
  /// timed by it and shows throughout (measured: the samples' text layers
  /// have none).
  List<ClipSpan> within(List<ClipLayer> layers) {
    var spans = [(start: 0, end: duration)];
    for (final layer in layers) {
      if (trackOf(layer) case final track?) {
        spans = _overlap(spans, [
          for (final piece in track.pieces) ?inCut(piece.span),
        ]);
      }
    }
    return spans;
  }

  /// [span] in cut frames, inside the cut — null when nothing is left.
  ClipSpan? inCut(ClipSpan span) {
    final from = math.max(0, span.start - start);
    final to = math.min(duration, span.end - start);
    return to > from ? (start: from, end: to) : null;
  }
}

/// Where both [a] and [b] are.
List<ClipSpan> _overlap(List<ClipSpan> a, List<ClipSpan> b) => [
  for (final x in a)
    for (final y in b)
      if (math.min(x.end, y.end) > math.max(x.start, y.start))
        (start: math.max(x.start, y.start), end: math.min(x.end, y.end)),
];

/// How a row stands among the others: as the layer of the file it is does
/// there ([_Planner.standingOf]).
final class _Standing {
  const _Standing({
    required this.visible,
    required this.blend,
    required this.color,
    this.opacity = 1,
    this.clips = false,
    this.move,
  });

  /// A row across the cels, showing them as [look] — at 100%, each picture
  /// baked at its own opacity (Q5).
  _Standing.across(ClipRowLook look)
    : this(visible: look.visible, blend: look.blend, color: look.color);

  static const plain = _Standing(
    visible: true,
    blend: LayerBlendMode.normal,
    color: null,
  );

  final bool visible;
  final double opacity;
  final LayerBlendMode blend;

  /// Clipped to the layer under it, as in CLIP STUDIO (I-92-Q3 a).
  final bool clips;

  /// Its layer colour — a folder's over all it holds, as there.
  final LayerColor? color;

  /// How its clips move it: a 2D camera folder as the camera it is, moving
  /// what it holds, any other as itself — null for one no clip moves.
  final _Moved? move;

  /// This, by a row of pictures: none passes what it holds through by its
  /// own word, which is a folder's ([LayerBlendMode.optionsFor]).
  _Standing get asPictures => _Standing(
    visible: visible,
    opacity: opacity,
    blend: blend.isolatesGroup ? blend : LayerBlendMode.normal,
    clips: clips,
    color: color,
    move: move,
  );

  /// [row] standing so, in [view]'s cut.
  Layer on(Layer row, _CutView view) => row.copyWith(
    isVisible: visible,
    opacity: opacity,
    blendMode: blend,
    clipsToBelow: clips,
    layerColor: color,
    transformTrack: move?.trackIn(view),
  );
}

/// A row as planned, before a cut gives it its place: [ids] holds its id in
/// every cut, the first one canonical.
sealed class _Row {
  _Row(this.parent, this.ids, this.stands);

  final _FolderRow? parent;
  final List<LayerId> ids;
  final _Standing stands;

  /// What the row is called in every cut.
  String get name;

  Layer layerIn(int cut, _CutView view) =>
      stands.on(holdingIn(cut, view), view);

  /// The row in [cut] with what it holds there, whatever way it stands.
  Layer holdingIn(int cut, _CutView view);
}

final class _FolderRow extends _Row {
  _FolderRow(
    super.parent,
    super.ids,
    super.stands, {
    required this.name,
    required this.collapsed,
  });

  @override
  final String name;
  final bool collapsed;

  @override
  Layer holdingIn(int cut, _CutView view) => createFolderLayer(
    id: ids[cut],
    name: name,
    parentId: parent?.ids[cut],
  ).copyWith(collapsed: collapsed);
}

/// A layer outside every cel: one picture, held wherever its timeline shows
/// it.
final class _PictureRow extends _Row {
  _PictureRow(
    super.parent,
    super.ids,
    super.stands, {
    required this.source,
    required this.folders,
    required this.frame,
    required this.shownInPart,
  });

  final ClipLayer source;

  /// The folders above [source] — whose clips are its clips too.
  final List<ClipLayer> folders;
  final Frame frame;

  /// Whether some timeline shows it on PART of a cut only — the row is then
  /// an animation row holding its picture where it shows (Q8). The 겸용
  /// cuts share the row, so one such timeline makes it that on all of them.
  final bool shownInPart;

  @override
  String get name => source.name;

  @override
  Layer holdingIn(int cut, _CutView view) {
    final shown = view.within([...folders, source]);
    return Layer(
      id: ids[cut],
      name: name,
      kind: shownInPart ? LayerKind.animation : LayerKind.image,
      frames: [frame],
      timeline: shownInPart
          ? {
              for (final span in shown)
                span.start: TimelineExposure.drawing(
                  frame.id,
                  length: span.end - span.start,
                ),
            }
          // Held from the head; the covering law shapes it into the image
          // row's one cel and its hold (`cutWithCoveringImageRows`).
          : shown.isEmpty
          ? const {}
          : {0: TimelineExposure.drawing(frame.id, length: view.duration)},
      folderId: parent?.ids[cut],
    );
  }
}

/// The row of an animation folder's cels: one per CLIP STUDIO cel, timed by
/// each cut's own timeline.
///
/// It stands as the folder where its cels hold their layers, and as the top
/// ones look where it is the base of the rows the others make: its eye is
/// off, then, where most cels' top layer is hidden.
final class _CelRow extends _Row {
  _CelRow(
    super.parent,
    super.ids,
    super.stands, {
    required this.folder,
    required this.folders,
    required this.bank,
  });

  final ClipLayer folder;

  /// The folders above [folder] — whose clips cut its cels down.
  final List<ClipLayer> folders;

  /// One cel per CLIP STUDIO cel, named as there.
  final List<Frame> bank;

  @override
  String get name => folder.name;

  @override
  Layer holdingIn(int cut, _CutView view) => rederiveRunBehaviors(
    Layer(
      id: ids[cut],
      name: name,
      frames: bank,
      timeline: _exposures(view),
      kind: LayerKind.animation,
      folderId: parent?.ids[cut],
    ),
    // A cut that has not landed owes no のりしろ (the tvp planner's word).
    drawnFrameCount: view.duration,
  );

  /// The blocks [view]'s timeline keys: each cel from its key to the next
  /// one or the end of its clip — never into the next clip — and only where
  /// the folders above show at all. A breakdown label inside a block is its
  /// dot; one on the block's own head says nothing more.
  SplayTreeMap<int, TimelineExposure> _exposures(_CutView view) {
    final out = SplayTreeMap<int, TimelineExposure>();
    final track = view.trackOf(folder);
    if (track == null) {
      return out;
    }
    final byName = {for (final cel in bank) cel.name: cel.id};
    final above = view.within(folders);
    for (final piece in track.pieces) {
      final keys = piece.cels;
      for (var k = 0; k < keys.length; k += 1) {
        final frameId = byName[keys[k].cel];
        final until = k + 1 < keys.length ? keys[k + 1].frame : piece.span.end;
        final held = view.inCut((
          start: math.max(keys[k].frame, piece.span.start),
          end: math.min(until, piece.span.end),
        ));
        if (frameId == null || held == null) {
          continue;
        }
        for (final block in _overlap([held], above)) {
          final head = block.start + view.start;
          final end = block.end + view.start;
          out[block.start] = TimelineExposure.drawing(
            frameId,
            length: block.end - block.start,
            // Each Clip Studio mark as its label says it is
            // (I-130-csp-import-Q1). ↩️Every one read as mark 2, the ●
            // there was before I-130, then (Q2) as the default mark, until
            // the kinds were read.
            breakdownMarks: {
              for (final MapEntry(key: frame, value: mark)
                  in track.breakdownMarks.entries)
                if (frame > head && frame < end) frame - head: mark,
            },
          );
        }
      }
    }
    return out;
  }
}

/// A line of the cels' other layers ([clipCelLines]) — below the base,
/// synced to it: one mirror cel per base cel, the always-mirror shape
/// (`cutWithReconciledAttachedMirrors`) made here rather than by the first
/// write. Its eye is off for a line of the cels' hidden layers.
final class _AttachRow extends _Row {
  _AttachRow(super.parent, super.ids, super.stands, {required this.base});

  final _CelRow base;

  /// Given once every row is planned ([_CelsInRows.name]).
  @override
  late final String name;

  /// [frameId]'s mirror cel — under the canonical member's id, so every 겸용
  /// cut names the same one (F-278).
  FrameId mirrorOf(FrameId frameId) => attachedMirrorCelId(ids.first, frameId);

  @override
  Layer holdingIn(int cut, _CutView view) => Layer(
    id: ids[cut],
    name: name,
    frames: [
      for (final cel in base.bank)
        Frame(id: mirrorOf(cel.id), duration: 1),
    ],
    timeline: const {},
    kind: LayerKind.animation,
    // An attach row is born off the sheet (`addAttachedLayer`).
    onTimesheet: false,
    attachedToLayerId: base.ids[cut],
    attachedPlacement: AttachedPlacement.below,
    attachedMode: AttachedMode.synced,
    baseFrameLinks: {for (final cel in base.bank) cel.id: mirrorOf(cel.id)},
    folderId: parent?.ids[cut],
  );
}

/// A cel on its way in, its layers with it.
final class _CelComing {
  _CelComing(this.where, this._bake);

  /// Its animation folder and it, as a warning names it (`A / 3`).
  final String where;

  /// Told each of its pictures, by the number of the layer it is.
  final void Function(int number, ClipLayer source, String where) _bake;

  /// How many of its layers have come.
  int made = 0;

  /// The number of [layer], the next of them: the lowest is the first.
  int numbered(ClipLayer layer) {
    made += 1;
    if (layer.hasPicture) {
      _bake(made, layer, where);
    }
    return made;
  }
}

/// What the planner bakes, before the cuts are made.
typedef _Bake = ({
  _Row row,
  PictureId picture,
  ClipLayer source,
  String label,
  double alpha,
});

final class _Planner {
  _Planner({
    required ClipCelLayersAs celLayers,
    required this.views,
    required this.mint,
    required List<ImportWarning> warnings,
    required Map<String, String> soundPaths,
    required this.frameOrigin,
    required this.canvas,
  }) : left = _LeftBehind(warnings),
       sounds = _SoundRows(
         views: views,
         mint: mint,
         warnings: warnings,
         paths: soundPaths,
       ) {
    _land = switch (celLayers) {
      ClipCelLayersAs.attachRows => _CelsInRows(this),
      ClipCelLayersAs.innerLayers => _CelsHoldingTheirs(this),
    };
  }

  final List<_CutView> views;
  final ImportIdMint mint;
  final _LeftBehind left;

  /// Where the animation folders' cels land.
  late final _CelsLand _land;

  /// Where the shooting frame's top-left stands on the canvas — the
  /// canvas's own, for a file with no frame.
  final CanvasPoint frameOrigin;

  /// The file's canvas, every cut's.
  final CanvasSize canvas;

  /// Bottom first, the order a cut stores.
  final rows = <_Row>[];
  final bakes = <_Bake>[];

  /// The sound layers the walk meets, which play on each cut's SE rows.
  final _SoundRows sounds;

  /// See [ClipImportPlan.paper].
  ProjectBackground? paper;

  /// A row's ids, one in each cut.
  List<LayerId> mintIds() => [for (final _ in views) mint.nextLayerId()];

  /// Cut [i] as the file shows it, on its [canvas]: every row's layer in
  /// it, its own sound rows, and its [camera] — the cut's own where that is
  /// null.
  Cut cutIn(int i, {required CutId cutId, required CutCamera? camera}) {
    final view = views[i];
    final cut = cutWithCoveringImageRows(
      importedCut(
        defaultCut: createDefaultCut(
          cutId: cutId,
          name: view.name,
          layerId: mint.nextLayerId(),
          canvasSize: canvas,
        ),
        layers: [
          for (final row in rows) row.layerIn(i, view),
          // Each cut's sound as SE rows of its own, the way the file keeps
          // it — the door lifts them onto the track.
          ...sounds.rowsIn(view),
        ],
        duration: view.duration,
      ),
      drawnFrameCount: view.duration,
    );
    return camera == null ? cut : cut.copyWith(camera: camera);
  }

  /// Plans every row of the tree under [root].
  void plan(ClipLayer root) {
    walk(root, null, const []);
    _land.name(rows);
  }

  /// Plans [folder]'s children, bottom to top, into [parent]; [folders] are
  /// the file's folders above them.
  void walk(ClipLayer folder, _FolderRow? parent, List<ClipLayer> folders) {
    for (final child in folder.children) {
      if (child.isAnimationFolder) {
        left.sayNotApplied(child, child.name);
        rows.addAll(_land.rowsOf(child, parent: parent, folders: folders));
      } else if (child.isFolder) {
        left.sayNotApplied(child, child.name);
        final row = folderRowOf(child, parent);
        walk(child, row, [...folders, child]);
        // A folder row sits directly above its members.
        rows.add(row);
      } else {
        _outsideLayer(child, parent, folders);
      }
    }
  }

  _FolderRow folderRowOf(ClipLayer folder, _FolderRow? parent) => _FolderRow(
    parent,
    mintIds(),
    standingOf(folder),
    name: folder.name,
    collapsed: folder.isCollapsed,
  );

  /// How [layer]'s row stands, as it does.
  _Standing standingOf(ClipLayer layer) => _Standing(
    visible: layer.isShown,
    opacity: layer.opacity / _fullOpacity,
    blend: left.blendOf(layer, layer.name),
    clips: layer.clipped,
    color: layer.layerColor,
    move: _moveOf(layer),
  );

  /// [layer]'s move: its camera's for a 2D camera folder, resting where its
  /// placement says ([ClipLayer.camera]); its own for any other layer a
  /// clip keys the placement of — and said where a clip of its keys a way
  /// this import does not read. Null for a layer no clip moves, which
  /// keeps no transform.
  _Moved? _moveOf(ClipLayer layer) {
    final moves = [
      for (final view in views) ...?view.trackOf(layer)?.moves,
    ];
    final moved = switch (layer.camera) {
      final rest? => _CameraFolder(layer, rest, frameOrigin),
      null when moves.isNotEmpty => _OwnMove(layer, _OwnMove.restOn(canvas)),
      null => null,
    };
    final unread = moves.any(
      (move) => _Moved.curvesOf(move).any((curve) => curve.unread),
    );
    if (unread) {
      left.warnings.add(
        ImportWarning(
          'clipCurve',
          '{name}: some keys follow a curve this import does not read — it '
              'moves straight between them.',
          {'name': layer.name},
        ),
      );
    }
    return moved;
  }

  void _outsideLayer(
    ClipLayer layer,
    _FolderRow? parent,
    List<ClipLayer> folders,
  ) {
    // A sound plays on each cut's SE rows ([_SoundRows]), not in a row of
    // pictures.
    if (layer.kind == ClipLayerKind.sound) {
      left.sayNotApplied(layer, layer.name);
      sounds.add(layer, folders);
      return;
    }
    // Nor the paper under every row — the first, at the top of the tree:
    // it is the project's.
    final sheet = parent == null && rows.isEmpty && paper == null
        ? _projectPaperOf(layer)
        : null;
    if (sheet != null) {
      paper = sheet;
      return;
    }
    if (!left.comesIn(layer, layer.name)) {
      return;
    }
    final ids = mintIds();
    final frame = Frame(
      id: mint.nextFrameId(ids.first),
      duration: 1,
      // Named, as a 겸용 cut's image row links by its picture's name
      // (F-98 · F-278: 「이름이 같아야만 링크」) — so an edit in one cut is
      // the picture every timeline shows, as it is in CLIP STUDIO. Named
      // `1`, not after its layer: 유저 10-09 — 「같은이름 공유시켜서
      // 수정하면 다른겸용컷 반영하려고 … 그런거라면 프레임이름 넣어도되」 ·
      // 「이름을 레이어이름이아니라 1이란던가 좀 심플하게」.
      name: '1',
    );
    final row = _PictureRow(
      parent,
      ids,
      standingOf(layer),
      source: layer,
      folders: folders,
      frame: frame,
      shownInPart: views.any((view) {
        final shown = view.within([...folders, layer]).fold(
          0,
          (frames, span) => frames + span.end - span.start,
        );
        return shown > 0 && shown < view.duration;
      }),
    );
    rows.add(row);
    if (layer.hasPicture) {
      bakes.add((
        row: row,
        picture: PictureId.first(frame.id),
        source: layer,
        label: layer.name,
        alpha: 1,
      ));
    }
  }

  /// [folder]'s cels some timeline places, in the order they first come —
  /// the cuts' order, then each one's frames.
  List<ClipLayer> placedCelsOf(ClipLayer folder) {
    final byName = <String, ClipLayer>{};
    for (final cel in folder.children) {
      byName.putIfAbsent(cel.name, () => cel);
    }
    final placed = <String>{};
    var missing = 0;
    for (final view in views) {
      for (final piece in view.trackOf(folder)?.pieces ?? const <ClipPiece>[]) {
        for (final key in piece.cels) {
          if (byName.containsKey(key.cel)) {
            placed.add(key.cel);
          } else {
            missing += 1;
          }
        }
      }
    }
    left.sayCount(
      'clipUnplaced',
      '{name}: {count} cels are on no timeline — not imported.',
      folder.name,
      folder.children.length - placed.length,
    );
    left.sayCount(
      'clipNoSuchCel',
      '{name}: {count} keys name a cel the folder does not hold.',
      folder.name,
      missing,
    );
    return [for (final name in placed) byName[name]!];
  }
}

/// What an animation folder's rows are, and where the layers inside its cels
/// land — what the two ways those come in ([ClipCelLayersAs]) differ in.
sealed class _CelsLand {
  _CelsLand(this.plan);

  /// What mints their rows and takes their pictures.
  final _Planner plan;

  /// The animation [folder] as rows in [parent], the lowest first, with the
  /// cels it places ([_Planner.placedCelsOf]). [folders] are the file's
  /// folders above it.
  List<_Row> rowsOf(
    ClipLayer folder, {
    required _FolderRow? parent,
    required List<ClipLayer> folders,
  });

  /// Names what [rows], every row planned, wait to be told.
  void name(List<_Row> rows) {}
}

/// Each cel's layers in rows across the cels ([clipCelLines]), in a folder
/// row that is the animation folder (Q7): the base, and under it the attach
/// rows the layers beside their top ones make.
final class _CelsInRows extends _CelsLand {
  _CelsInRows(super.plan);

  /// The attach rows as they were made: each animation folder's from the
  /// top.
  final _attaches = <_AttachRow>[];

  /// Names every attach row as the app names one it adds below its base —
  /// `A-1`, `A-2` …, the first no row wears ([attachedLayerNameAmong]) —
  /// once every row is planned, so a name the file itself uses is passed
  /// over. 유저 10-09: 「레이어이름은 들쭉날쭉하니까 무시해도되. 그래서 그냥
  /// 우리방식대로 A라는 기준레이어랑 A-1 이런식으로 해줘」 — the cels' layers'
  /// own names differ cel to cel (measured on the samples). ↩️They were
  /// `A-2`, `A-3` from the top, MoArt's form — a second naming rule beside
  /// the app's own.
  @override
  void name(List<_Row> rows) {
    final used = {
      for (final row in rows)
        if (row is! _AttachRow) row.name,
    };
    for (final row in _attaches) {
      row.name = attachedLayerNameAmong(
        row.base.name,
        used,
        AttachedPlacement.below,
      );
      used.add(row.name);
    }
  }

  @override
  List<_Row> rowsOf(
    ClipLayer folder, {
    required _FolderRow? parent,
    required List<ClipLayer> folders,
  }) {
    final folderRow = plan.folderRowOf(folder, parent);
    final cels = plan.placedCelsOf(folder);
    final leaves = [for (final cel in cels) _leavesOf(cel, folder)];
    final (base: baseLine, :under, :crossed) = clipCelLines(leaves);
    final ids = plan.mintIds();
    // A folder whose cels hold no layer still has its base, empty.
    final base = _CelRow(
      folderRow,
      ids,
      baseLine == null ? _Standing.plain : _Standing.across(baseLine.look),
      folder: folder,
      folders: folders,
      bank: [
        for (final cel in cels)
          Frame(
            id: plan.mint.nextFrameId(ids.first),
            duration: 1,
            name: cel.name,
          ),
      ],
    );
    if (baseLine != null) {
      _bake(base, baseLine, (cel) => base.bank[cel].id);
    }
    final attaches = [
      for (final line in under) _attachRowOf(base, line, folderRow),
    ];
    _attaches.addAll(attaches);
    _sayAboutRows(folder, cels, leaves);
    plan.left.sayCount(
      'clipLineOrder',
      '{name}: in {count} cels two layers stand in the other order than in '
      'CLIP STUDIO — where they overlap they can look different.',
      folder.name,
      crossed,
    );
    // The folder row sits directly above its members.
    return [...attaches.reversed, base, folderRow];
  }

  /// [line]'s row in [parent] below [base] — its pictures baked in, its
  /// name given once every row is planned ([name]).
  _AttachRow _attachRowOf(_CelRow base, ClipCelLine line, _FolderRow parent) {
    final row = _AttachRow(
      parent,
      plan.mintIds(),
      _Standing.across(line.look),
      base: base,
    );
    _bake(row, line, (cel) => row.mirrorOf(base.bank[cel].id));
    return row;
  }

  /// Bakes [line]'s pictures into [row] — each at its own opacity, the row
  /// at 100% (Q5).
  void _bake(_Row row, ClipCelLine line, FrameId Function(int cel) frameOf) {
    for (final (cel, leaf) in line.leaves) {
      if (leaf.layer.hasPicture) {
        plan.bakes.add((
          row: row,
          picture: PictureId.first(frameOf(cel)),
          source: leaf.layer,
          label: leaf.where,
          alpha: leaf.opacity,
        ));
      }
    }
  }

  /// [cel]'s layers, top to bottom — a folder inside it opened up, since a
  /// row across the cels is of one layer of each.
  List<ClipCelLeaf> _leavesOf(ClipLayer cel, ClipLayer folder) {
    final where = '${folder.name} / ${cel.name}';
    final out = <ClipCelLeaf>[];
    void visit(ClipLayer layer, List<ClipLayer> chain) {
      if (layer.isFolder) {
        plan.left.sayNotApplied(layer, where);
        plan.left.sayClipLost(layer, where);
        for (final child in layer.children.reversed) {
          visit(child, [...chain, layer]);
        }
        return;
      }
      // Left out before it takes a place, so the layers under it line up
      // as if it were not there.
      if (!plan.left.comesIn(layer, where)) {
        return;
      }
      plan.left.sayClipLost(layer, where);
      final own = plan.left.blendOf(layer, where);
      final blend = _blendUnder(
        own,
        // The cel's own folder is the exception when the animation folder
        // isolates: one cel shows at a time, so the cel meets nothing but
        // that folder's empty group, where every blend draws the same.
        chain.where(
          (inside) =>
              !(identical(inside, cel) && folder.composite != _passThrough),
        ),
        where,
      );
      out.add(
        ClipCelLeaf(
          layer: layer,
          opacity: chain.fold(
            layer.opacity / _fullOpacity,
            (value, inside) => value * inside.opacity / _fullOpacity,
          ),
          look: (
            blend: blend,
            visible: layer.isShown && chain.every((inside) => inside.isShown),
            color: chain.reversed.fold(
              layer.layerColor,
              (shown, inside) => switch (inside.layerColor) {
                final over? => shown?.shownIn(over) ?? over,
                null => shown,
              },
            ),
          ),
          spread:
              blend != own ||
              chain.any((inside) => inside.opacity < _fullOpacity),
          where: where,
        ),
      );
    }

    visit(cel, const []);
    return out;
  }

  /// The blend a layer of its [own] meets what lies under its cel with, in
  /// [folders], the outermost first.
  ///
  /// An isolating folder decides how what it holds meets what lies under it:
  /// for a layer alone in it, the folder's blend IS the layer's, and the
  /// outermost one decides last.
  LayerBlendMode _blendUnder(
    LayerBlendMode own,
    Iterable<ClipLayer> folders,
    String where,
  ) {
    var blend = own;
    for (final inside in folders.toList().reversed) {
      if (inside.composite != _passThrough) {
        blend = plan.left.blendOf(inside, where);
      }
    }
    return blend;
  }

  void _sayAboutRows(
    ClipLayer folder,
    List<ClipLayer> cels,
    List<List<ClipCelLeaf>> leaves,
  ) {
    if (cels.any((cel) => cel.isFolder)) {
      plan.left.warnings.add(
        ImportWarning(
          'clipCelLayers',
          '{name}: the layers inside its cels became rows — by their names '
          'where cels share them, else by their place from the top; their '
          'own names and folders are not kept.',
          {'name': folder.name},
        ),
      );
    }
    plan.left.sayCount(
      'clipSpread',
      '{name}: in {count} cels a folder\'s opacity or blend went to each of '
      'its layers — where those layers overlap they can look different.',
      folder.name,
      leaves
          .where((cel) => cel.length > 1 && cel.any((leaf) => leaf.spread))
          .length,
    );
  }
}

/// Each cel holding its own layers and folders, in the one row that is the
/// animation folder.
final class _CelsHoldingTheirs extends _CelsLand {
  _CelsHoldingTheirs(super.plan);

  @override
  List<_Row> rowsOf(
    ClipLayer folder, {
    required _FolderRow? parent,
    required List<ClipLayer> folders,
  }) {
    final ids = plan.mintIds();
    final bank = <Frame>[];
    final standing = plan.standingOf(folder);
    final row = _CelRow(
      parent,
      ids,
      standing.asPictures,
      folder: folder,
      folders: folders,
      bank: bank,
    );
    for (final cel in plan.placedCelsOf(folder)) {
      final id = plan.mint.nextFrameId(ids.first);
      bank.add(
        Frame(
          id: id,
          duration: 1,
          name: cel.name,
          layers: _layersOf(
            cel,
            standing.blend,
            _CelComing('${folder.name} / ${cel.name}', (number, source, where) {
              plan.bakes.add((
                row: row,
                picture: PictureId.at(id, number),
                source: source,
                label: where,
                alpha: 1,
              ));
            }),
          ),
        ),
      );
    }
    return [row];
  }

  /// What [cel] holds, the lowest first, each layer told to [coming] as it
  /// comes in. [over] is its animation folder's blend.
  ///
  /// The cel is laid as [cel] is, which stands for it in CLIP STUDIO: a
  /// folder of what it holds, or the one layer it holds, laid plainly in it.
  CelLayers _layersOf(
    ClipLayer cel,
    LayerBlendMode over,
    _CelComing coming,
  ) {
    final nodes = cel.isFolder
        ? _nodesOf(cel, coming)
        : [?_layerOf(cel, coming)];
    plan.left.sayClipLost(cel, coming.where);
    final laying = _layingOfCel(cel, over, coming.where);
    // CLIP STUDIO's normal folder keeps in it the blends of what it holds,
    // be it the cel's or the animation folder, where a cel laid normally in
    // a row laid normally lets them out: the folder stands in the cel then.
    final keepsBlends =
        laying.blendMode == LayerBlendMode.normal &&
        switch (over) {
          LayerBlendMode.passThrough => cel.composite != _passThrough,
          LayerBlendMode.normal => true,
          // A row laid by a blend lays its cel as one picture.
          _ => false,
        } &&
        nodes.any(_blends);
    return CelLayers(
      nodes: [
        if (keepsBlends) CelFolder(nodes: nodes, name: cel.name) else ...nodes,
        // A cel has a layer to draw on, whatever of it stayed out.
        if (coming.made == 0) CelLayer.first,
      ],
      laying: laying,
    );
  }

  List<CelLayerNode> _nodesOf(ClipLayer folder, _CelComing coming) {
    final where = coming.where;
    plan.left.sayNotApplied(folder, where);
    return [
      for (final child in folder.children)
        if (child.isFolder)
          CelFolder(
            nodes: _nodesOf(child, coming),
            name: child.name,
            laying: _layingOf(child, where),
            collapsed: child.isCollapsed,
          )
        else
          ?_layerOf(
            child,
            coming,
            name: child.name,
            laying: _layingOf(child, where),
          ),
    ];
  }

  /// [layer] as a layer of the cel [coming] in — null for a kind that stays
  /// out, which takes no number.
  CelLayer? _layerOf(
    ClipLayer layer,
    _CelComing coming, {
    String? name,
    CelLaying laying = laidPlain,
  }) => plan.left.comesIn(layer, coming.where)
      ? CelLayer(number: coming.numbered(layer), name: name, laying: laying)
      : null;

  /// Whether [node] is laid on what lies under it another way than normally.
  static bool _blends(CelLayerNode node) => switch (node) {
    CelFolder(:final nodes)
        when node.laying.blendMode == LayerBlendMode.passThrough =>
      nodes.any(_blends),
    _ => node.laying.blendMode != LayerBlendMode.normal,
  };

  /// How [cel] lays what it holds: as it stands in its animation folder,
  /// laid [over] it all, but for its clip, which is said
  /// ([_LeftBehind.sayClipLost]).
  ///
  /// A cel laid normally lets what it holds through to what lies under its
  /// row, and passing through is no word of its own. And its blend is one
  /// only in an animation folder that passes through: one cel shows at a
  /// time, so in any other it meets nothing but that folder's empty group,
  /// where every blend draws the same.
  CelLaying _layingOfCel(ClipLayer cel, LayerBlendMode over, String where) {
    final laying = _layingOf(cel, where);
    return (
      opacity: laying.opacity,
      blendMode: over.isolatesGroup || !laying.blendMode.isolatesGroup
          ? LayerBlendMode.normal
          : laying.blendMode,
      isVisible: laying.isVisible,
      clipsToBelow: false,
      layerColor: laying.layerColor,
    );
  }

  CelLaying _layingOf(ClipLayer layer, String where) => (
    opacity: layer.opacity / _fullOpacity,
    blendMode: plan.left.blendOf(layer, where),
    isVisible: layer.isShown,
    clipsToBelow: layer.clipped,
    layerColor: layer.layerColor,
  );
}

/// What of the file's layers cannot come over, said into [warnings] as it is
/// met.
final class _LeftBehind {
  _LeftBehind(this.warnings);

  final List<ImportWarning> warnings;

  /// Layers whose blend was already said to have no equivalent.
  final _blendsSaid = <int>{};

  /// Names [layer] by [name] where it is clipped to the one under it and is
  /// not here: a cel, of which one shows at a time, with none under it to be
  /// cut by — or, where its layers stand in rows across the cels, one inside
  /// it ([_CelsInRows]).
  void sayClipLost(ClipLayer layer, String name) {
    if (layer.clipped) {
      warnings.add(clippingNotApplied(name));
    }
  }

  /// Says [count] of something about [name] — when there is any.
  void sayCount(String key, String template, String name, int count) {
    if (count > 0) {
      warnings.add(
        ImportWarning(key, template, {'name': name, 'count': '$count'}),
      );
    }
  }

  /// Whether [layer] comes in — said by [name] when it comes in short, or
  /// not at all. A kind this app does not carry is left out in every
  /// decoder's one word (유저 10-09); a sound belongs on the SE rows; what
  /// CLIP STUDIO draws over one that comes in is [sayNotApplied].
  bool comesIn(ClipLayer layer, String name) {
    final (said, comes) = switch (layer.kind) {
      ClipLayerKind.vector => (
        ImportWarning(
          'clipVector',
          '{name}: vector layer — drawn with a round pen; its brush\'s '
              'shape and texture are not kept.',
          {'name': name},
        ),
        true,
      ),
      ClipLayerKind.sound => (
        ImportWarning('clipSound', '{name}: sound layer not imported.', {
          'name': name,
        }),
        false,
      ),
      ClipLayerKind.paper ||
      ClipLayerKind.fill ||
      ClipLayerKind.other => (unsupportedLayerKind(name), false),
      ClipLayerKind.root ||
      ClipLayerKind.folder ||
      ClipLayerKind.raster ||
      ClipLayerKind.picture ||
      ClipLayerKind.lettering => (null, true),
    };
    if (said != null) {
      warnings.add(said);
    }
    if (comes) {
      sayNotApplied(layer, name);
    }
    return comes;
  }

  /// Names [layer] by [name] where CLIP STUDIO keeps something of it that
  /// no row here does — an effect of its properties on, a mask on that its
  /// picture is not baked through ([clipBakedMaskOf]), a lock — in every
  /// decoder's words for them: a folder as much as a layer, since either
  /// can wear them.
  ///
  /// ↩️Clipped to the layer under it was one of them, until a row clipped
  /// (I-92): a folder and a layer outside every cel come in clipped as
  /// they were ([_Standing.clips]), and one inside a cel
  /// that holds it ([_CelsHoldingTheirs]). Any other is said ([sayClipLost]).
  void sayNotApplied(ClipLayer layer, String name) {
    if (layer.effectsOn) {
      warnings.add(layerEffectsNotApplied(name));
    }
    if (layer.mask != null && clipBakedMaskOf(layer) == null) {
      warnings.add(layerMaskNotApplied(name));
    }
    if (layer.locked) {
      warnings.add(lockNotImported(name));
    }
  }

  /// [layer]'s blend here, said once when there is none. Pass-through is a
  /// folder's word: a layer carrying it draws as normal.
  LayerBlendMode blendOf(ClipLayer layer, String name) {
    final mode = clipBlendModes[layer.composite];
    if (mode == null) {
      if (_blendsSaid.add(layer.id)) {
        warnings.add(
          ImportWarning(
            'clipBlend',
            '{name}: blend mode {mode} has no equivalent — set to normal.',
            {'name': name, 'mode': '${layer.composite}'},
          ),
        );
      }
      return LayerBlendMode.normal;
    }
    return mode == LayerBlendMode.passThrough && !layer.isFolder
        ? LayerBlendMode.normal
        : mode;
  }
}


/// The file's sound layers outside the cels, as each cut's SE rows — what a
/// sound layer becomes, apart from the rows of pictures the walk plans (유저
/// 10-09: 「소리도 가져오게 못하나? 단일파일안에있을거아냐」).
final class _SoundRows {
  _SoundRows({
    required this.views,
    required this.mint,
    required this.warnings,
    required this.paths,
  });

  final List<_CutView> views;
  final ImportIdMint mint;
  final List<ImportWarning> warnings;

  /// Where each sound was taken out to, by its [ClipSound.objectUuid].
  final Map<String, String> paths;

  /// The sound layers as the walk met them, each with the folders above it.
  final _layers = <(ClipLayer, List<ClipLayer>)>[];

  /// Takes [layer], under [folders], in — and says what of it cannot come.
  void add(ClipLayer layer, List<ClipLayer> folders) {
    _layers.add((layer, folders));
    _sayAbout(layer);
  }

  /// [view]'s cut's SE rows: one per sound layer its timeline plays, a block
  /// for each clip of the layer's track — from where the clip's cue starts
  /// the sound, or the cut's head, to the clip's end, cut down where the
  /// folders above do not show — playing the sound from the second the cue
  /// says, at its volume. A hidden layer is a MUTED row: a CLIP STUDIO sound
  /// layer's eye is whether it is heard, and an SE row's mute is the audio
  /// counterpart of an eye ([Layer.muted]).
  List<Layer> rowsIn(_CutView view) {
    final fps = view.timeline?.fps ?? 0;
    final out = <Layer>[];
    for (final (layer, folders) in _layers) {
      final placed = <(ClipSoundCue, ClipSpan, String)>[];
      for (final cue in view.trackOf(layer)?.sounds ?? const <ClipSoundCue>[]) {
        final path = paths[cue.player];
        final held = view.inCut((start: cue.frame, end: cue.span.end));
        if (path == null || held == null) {
          continue;
        }
        for (final block in _overlap([held], view.within(folders))) {
          placed.add((cue, block, path));
        }
      }
      if (placed.isEmpty) {
        continue;
      }
      final id = mint.nextLayerId();
      final frames = <Frame>[];
      final clips = <AudioClip>[];
      final timeline = SplayTreeMap<int, TimelineExposure>();
      for (final (cue, block, path) in placed) {
        final frameId = mint.nextFrameId(id);
        frames.add(Frame(id: frameId, duration: 1));
        clips.add(
          AudioClip(
            filePath: path,
            frameId: frameId,
            // The cue's second, and the frames the block starts past it.
            offsetFrames: math.max(
              0,
              (cue.startSeconds * fps).round() +
                  block.start +
                  view.start -
                  cue.frame,
            ),
            gain: math.max(0, cue.volume),
          ),
        );
        timeline[block.start] = TimelineExposure.drawing(
          frameId,
          length: block.end - block.start,
        );
      }
      out.add(
        Layer(
          id: id,
          name: layer.name,
          kind: LayerKind.se,
          frames: frames,
          timeline: timeline,
          audioClips: clips,
          muted: !(layer.isShown && folders.every((folder) => folder.isShown)),
        ),
      );
    }
    return out;
  }

  /// Says what of [layer]'s sound does not come over: a clip whose sound
  /// the file does not hold, one CLIP STUDIO plays at another speed —
  /// played at its own — and one whose volume moves within it — held
  /// where it starts.
  void _sayAbout(ClipLayer layer) {
    final cues = [
      for (final view in views) ...?view.trackOf(layer)?.sounds,
    ];
    void say(bool Function(ClipSoundCue cue) when, String key, String text) {
      if (cues.any(when)) {
        warnings.add(ImportWarning(key, text, {'name': layer.name}));
      }
    }

    say(
      (cue) => paths[cue.player] == null,
      'clipSoundMissing',
      '{name}: its sound is not in the file — not played.',
    );
    say(
      (cue) => (cue.speed - 1).abs() > 0.001,
      'clipSoundSpeed',
      '{name}: CLIP STUDIO plays it at another speed — it plays at its own '
          'here.',
    );
    say(
      (cue) => cue.volumeVaries,
      'clipSoundVolume',
      '{name}: its volume moves within its clip — held where the clip '
          'starts.',
    );
  }
}

/// Every cut's camera: the shooting frame, still — CLIP STUDIO's own camera
/// does not move (유저 10-13: 「진짜 존재하는 카메라는 고정되있음」); its 2D
/// camera folders move what they hold ([_CameraFolder]). Null for a file
/// with no frame, whose cuts keep their own.
CutCamera? _shootingCamera(ClipDocument document) => switch (document.frame) {
  final frame? => CutCamera(
    keyframes: {
      0: CameraPose(center: CanvasPoint(x: frame.centerX, y: frame.centerY)),
    },
  ),
  null => null,
};

/// How a layer's track moves it, the app's way: its row's transform, posed
/// on every frame the cut shows the layer as the clip there places it, and
/// keyed the way every imported move is ([transformTrackOfFramePoses]). One
/// reading of the clips' curves ([ClipMove]) and two meanings of the
/// placement they key: a 2D camera folder's is its camera's
/// ([_CameraFolder]), any other layer's its own ([_OwnMove]).
sealed class _Moved {
  _Moved(this.layer, this.rest);

  final ClipLayer layer;

  /// Where it stands where no clip of its track moves it.
  final ClipPlacement rest;

  /// [move]'s curves.
  static List<ClipCurve> curvesOf(ClipMove move) => [
    move.x,
    move.y,
    move.scaleX,
    move.scaleY,
    move.degrees,
    move.pivotX,
    move.pivotY,
  ];

  /// Its transform in [view]: the pose on every frame the cut shows the
  /// layer on — inside its track's clips as each moves it, at its [rest]
  /// where the timeline has no track for it — made keys the way every
  /// imported move is ([transformTrackOfFramePoses]). Between its clips
  /// CLIP STUDIO shows nothing of the layer, so no frame there asks for
  /// anything; a cut that never shows it holds it at its rest. Null for a
  /// cut it has no transform in.
  TransformTrack? trackIn(_CutView view) {
    final track = view.trackOf(layer);
    final poses = SplayTreeMap<int, LayerPoseSample>();
    for (var frame = 0; frame < view.duration; frame += 1) {
      if (_placementAt(view.start + frame, track) case final placement?) {
        poses[frame] = poseOf(placement);
      }
    }
    if (poses.isEmpty) {
      poses[0] = poseOf(rest);
    }
    return transformTrackOfFramePoses(poses, keyedOn: _keyedOn(view, track));
  }

  /// The transform that shows what [placement] places.
  LayerPoseSample poseOf(ClipPlacement placement);

  /// The curves of [move] that key the transform's anchor and its position.
  ({List<ClipCurve> anchor, List<ClipCurve> position}) lanesOf(ClipMove move);

  /// The cut frames the clips of [track] key each lane on (I-89 ⑦): the
  /// anchor and the position where their curves are keyed ([lanesOf]), the
  /// scale and the turn where theirs are.
  TransformKeyFrames _keyedOn(_CutView view, ClipTrack? track) {
    final moves = track?.moves ?? const <ClipMove>[];
    List<int> on(Iterable<ClipCurve> curves) => [
      for (final curve in curves)
        for (final frame in curve.keyedFrames) frame - view.start,
    ];
    return (
      anchorPoint: on([for (final move in moves) ...lanesOf(move).anchor]),
      position: on([for (final move in moves) ...lanesOf(move).position]),
      scale: on([
        for (final move in moves) ...[move.scaleX, move.scaleY],
      ]),
      rotation: on([for (final move in moves) move.degrees]),
    );
  }

  /// Where the layer stands on the timeline's [frame]: the move of the
  /// clip there, its values the clip keys nothing for at its [rest] — null
  /// where no clip of [track] shows the layer.
  ClipPlacement? _placementAt(int frame, ClipTrack? track) {
    if (track == null) {
      return rest;
    }
    bool holds(ClipSpan span) => span.start <= frame && frame < span.end;
    if (!track.pieces.any((piece) => holds(piece.span))) {
      return null;
    }
    final moves = track.moves.where((move) => holds(move.span));
    if (moves.isEmpty) {
      return rest;
    }
    final move = moves.first;
    double at(ClipCurve curve, double resting) =>
        curve.at(frame.toDouble()) ?? resting;
    return (
      scaleX: at(move.scaleX, rest.scaleX),
      scaleY: at(move.scaleY, rest.scaleY),
      degrees: at(move.degrees, rest.degrees),
      x: at(move.x, rest.x),
      y: at(move.y, rest.y),
      pivotX: at(move.pivotX, rest.pivotX),
      pivotY: at(move.pivotY, rest.pivotY),
    );
  }
}

/// A 2D camera folder, the app's way: the folder row it is anyway, named as
/// it is, its transform moving what it holds as CLIP STUDIO shows that
/// through the camera (유저 10-13, 보드
/// `clip-camera-folder-is-a-folder-transform`: 「클립은 tvp의 카메라같은
/// 개념이 아님. 카메라인척하는 ae의 트랜스폼임 … 카메라폴더는 그냥 폴더에
/// 트랜스폼 움직이는걸로 구현하는게 확실할듯. 이름은 카메라폴더 이름 그대로」).
/// A file may hold several, each moving its own; what stands outside them
/// is seen through the still frame ([_shootingCamera]). ↩️The first camera
/// folder was the cut's camera, moving everything, and a second was only
/// said (10-09, 「카메라는 우리방식이 제일 좋다고 생각하니 모아트는
/// 참고만하고 우리방식대로」 — the way stays ours).
///
/// The camera's picture is the shooting frame, placed on the canvas the
/// way a picture is ([clipPlaced]): its pivot `c` on the point `p`, scaled
/// by `s` and turned by `θ` about it — `P(u) = p + R(θ)·s·(u − c)`. What
/// it sees on its own `u` shows on the frame's, `f0 + u` (`f0` the frame's
/// top-left), so the folder's picture at `q` shows at
/// `f0 + P⁻¹(q) = f0 + c + R(−θ)·(q − p) / s`: After Effects' transform
/// (`layerPoseMatrix`) with the anchor on `p`, the position on `f0 + c`,
/// the scale `1 / s` and the turn `−θ`. Measured on the user's camera
/// samples (2026-10-13): what two camera folders and a folder outside them
/// hold stands on CLIP STUDIO's first frame exactly where this puts it,
/// every pan moves it as its curves do, within half a pixel, and a zoom
/// and a turn are undone as said, about the pivot (memory
/// `csp-clip-format-notes` §3).
final class _CameraFolder extends _Moved {
  _CameraFolder(super.layer, super.rest, this.frameOrigin);

  /// The shooting frame's top-left, `f0`.
  final CanvasPoint frameOrigin;

  @override
  LayerPoseSample poseOf(ClipPlacement placement) {
    final scale = placement.scaleX;
    return (
      pose: TransformPose.uniform(
        center: CanvasPoint(
          x: frameOrigin.x + placement.pivotX,
          y: frameOrigin.y + placement.pivotY,
        ),
        zoom: scale > 0 && scale.isFinite ? 1 / scale : 1,
        rotationDegrees: placement.degrees.isFinite ? -placement.degrees : 0,
      ),
      anchorPoint: CanvasPoint(x: placement.x, y: placement.y),
    );
  }

  /// The anchor where the camera's point is keyed, the position where its
  /// pivot is.
  @override
  ({List<ClipCurve> anchor, List<ClipCurve> position}) lanesOf(
    ClipMove move,
  ) => (anchor: [move.x, move.y], position: [move.pivotX, move.pivotY]);
}

/// A layer a clip moves that is no camera — a folder, a cel folder, a
/// picture: its row's transform, as CLIP STUDIO places the layer (유저
/// 10-14, test4 「B (카메라 없이 레이어의 트랜스폼 키 움직임)」). It places
/// it as it places any picture — its pivot `c` on the point `p`, scaled by
/// axis and turned by `θ` about it, `P(u) = p + R(θ)·S·(u − c)` — which is
/// After Effects' transform as it stands: the anchor on `c`, the position
/// on `p`, the scale `S`, the turn `θ`; the camera's undone it
/// ([_CameraFolder]). Measured on test4: the cel folder's picture moved by
/// its position keys exactly (frame 9's (−51, 60) and frame 19's (−9, 67)
/// from frame 0's), on the ways its camera folder's moved on. ⚠️No sample's
/// layer scales or turns.
final class _OwnMove extends _Moved {
  _OwnMove(super.layer, super.rest);

  /// Unmoved — the pivot on the point, at [canvas]'s centre, where test4's
  /// layer kept its pivot.
  static ClipPlacement restOn(CanvasSize canvas) => (
    scaleX: 1,
    scaleY: 1,
    degrees: 0,
    x: canvas.width / 2,
    y: canvas.height / 2,
    pivotX: canvas.width / 2,
    pivotY: canvas.height / 2,
  );

  /// Null for a cut whose timeline keys no move of the layer — it stands
  /// there as it is drawn.
  @override
  TransformTrack? trackIn(_CutView view) =>
      (view.trackOf(layer)?.moves.isNotEmpty ?? false)
      ? super.trackIn(view)
      : null;

  @override
  LayerPoseSample poseOf(ClipPlacement placement) {
    double finite(double value, double otherwise) =>
        value.isFinite ? value : otherwise;
    return (
      pose: TransformPose(
        center: CanvasPoint(x: placement.x, y: placement.y),
        scaleX: finite(placement.scaleX, 1),
        scaleY: finite(placement.scaleY, 1),
        rotationDegrees: finite(placement.degrees, 0),
      ),
      anchorPoint: CanvasPoint(x: placement.pivotX, y: placement.pivotY),
    );
  }

  /// The anchor where the layer's pivot is keyed, the position where its
  /// point is.
  @override
  ({List<ClipCurve> anchor, List<ClipCurve> position}) lanesOf(
    ClipMove move,
  ) => (anchor: [move.pivotX, move.pivotY], position: [move.x, move.y]);
}
