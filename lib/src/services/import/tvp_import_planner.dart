/// PURE construction of the cut a TVPaint clip lands (the .tvpp reader's
/// converted model). The session mints ids and does the IO/decoding
/// around it; this decides SHAPE, so the whole interpretation is testable
/// without a byte of pixel data — the same split `media_import_planner`
/// uses.
///
/// Two decisions worth naming, because both are load-bearing:
///
/// **One cel per DRAWING, not per block.** Blocks sharing a
/// [TvpExposureBlock.sourceIndex] re-expose one cel rather than minting a
/// copy — that is what the timesheet must read and what keeps a project
/// from carrying duplicate rasters.
///
/// **Edge behaviours become live run behaviours, not baked frames.**
/// TVPaint's pre/post behaviour and Anicel's [TimelineRunEdgeMark] are
/// the same idea — the doc on [TimelineRunEdgeMode] says so outright
/// ("TVP-style N/H/R") — so a held BOOK layer arrives as one cel plus a
/// hold edge that refills itself when the cut length changes, not as 150
/// copies of the same drawing.
library;

import 'dart:collection';
import 'dart:math' as math;

import '../../core/path_names.dart';
import '../editing/default_cut_helpers.dart';
import '../../models/camera_pose.dart';
import '../../models/audio_clip.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_size.dart';
import '../../models/cut.dart';
import '../../models/cut_camera.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/import/tvp_import_model.dart';
import '../../models/layer.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/timeline_exposure.dart';
import '../../models/timeline_repeat.dart';
import 'camera_track.dart';
import 'media_import_planner.dart' show ImportIdMint, PlannedCelBake;
import 'tvp_typed_names.dart';
import '../../models/import/import_warning.dart';

/// One fully-formed cut, the cels to bake into it, and everything the
/// read could not carry over.
class TvpImportPlan {
  const TvpImportPlan({
    required this.cut,
    required this.bakes,
    required this.warnings,
    this.typedNames = const {},
  });

  final Cut cut;
  final List<PlannedCelBake> bakes;
  final List<ImportWarning> warnings;

  /// The rows that name more than one drawing alike: each drawing of the
  /// row, in the order the timeline first shows it, with the name typed for
  /// it. Which of them are one picture only their pixels say, so the bake
  /// settles them ([TvpPicturesOfTypedNames]); till then each is a cel of
  /// its own, named as another picture would be ([tvpCelsOfTypedNames]).
  final Map<LayerId, List<TvpTypedCel<FrameId>>> typedNames;
}

/// Builds the cut for [parsed]. [resolveFile] turns a block's file key
/// into something the session can read — for the .tvpp reader that is a
/// synthetic slot key resolved against the file bytes at bake time.
/// [unnamedMark] is the mark every dot wears, as the door heard the pick
/// (`AppFrameGridSettings.unnamedMark`).
///
/// 🪦A `fit` (default 1:1) rode on every planned bake here, and the door
/// never read it: a clip's cels are decoded tile for tile at the clip's
/// own size (`bakeCelTiles`), on a cut made at that size.
///
/// [camera] is [parsed]'s camera as [planTvpCamera] fits it, fitted by the
/// caller: ⚡the fit is nearly all of a plan's time (1.0 s of ER's 1.1 s,
/// 서피스 11-19), and it is pure, so the door fits it on the worker that
/// read the file (card F-621 ⑤) — while this plan, which names drawings
/// from the run's one count (`mintFrameId`), stays on the run's isolate.
TvpImportPlan planTvpImport({
  required TvpImportClip parsed,
  required CutCamera camera,
  required String Function(String relativePath) resolveFile,
  required ImportIdMint mint,
  required InbetweenMark unnamedMark,
  String? cutName,
}) {
  final warnings = [...parsed.warnings];
  final cutId = mint.nextCutId();
  final canvasSize = CanvasSize(width: parsed.width, height: parsed.height);
  final duration = parsed.frameCount;

  final layers = <Layer>[];
  final bakes = <PlannedCelBake>[];
  final typedNames = <LayerId, List<TvpTypedCel<FrameId>>>{};

  // [TvpImportClip.layers] is already bottom-first, and Cut.layers
  // paints in list order (first = bottom), so this loop preserves the
  // stack as it stood in TVPaint.
  for (final source in parsed.layers) {
    final layerId = mint.nextLayerId();
    if (source.isFolder) {
      // Folder rows come straight from the file's layer tree. Members
      // link up in the fix-up pass below — the
      // folder row sits after them in this bottom-first list, so its id
      // does not exist yet while they are built.
      layers.add(
        Layer(
          id: layerId,
          name: source.name,
          frames: const [],
          timeline: SplayTreeMap<int, TimelineExposure>(),
          opacity: source.opacity,
          blendMode: _blendModeFor(source, warnings),
          kind: LayerKind.folder,
          collapsed: source.collapsed,
        ),
      );
      continue;
    }
    final timeline = SplayTreeMap<int, TimelineExposure>();
    // The drawing a block shows, keyed by the instance that owns it —
    // this map is what makes a repeat re-expose instead of duplicate.
    final celByInstance = <int, FrameId>{};
    // Every drawing in the order the timeline first shows it, with the
    // name typed for it — named once all of them are known.
    final typed = <TvpTypedCel<FrameId>>[];

    for (final block in source.blocks) {
      var frameId = celByInstance[block.sourceIndex];
      if (frameId == null) {
        frameId = mint.nextFrameId(layerId);
        celByInstance[block.sourceIndex] = frameId;
        typed.add((cel: frameId, name: block.name));
        // 🪦An instance that named no file was said here (`tvpNoFile`) and
        // its cel left empty — a JSON export's link with no file. The .tvpp
        // names every image slot's (`convertTvppClip`), and the JSON door
        // went in 78544c357 (저장 2026-12-01, card
        // a-tvpaint-picture-that-will-not-read-is-named-by-an-inner-key).
        bakes.add(
          PlannedCelBake(
            cutId: cutId,
            layerId: layerId,
            frameId: frameId,
            sourceFile: resolveFile(block.file),
          ),
        );
      }
      timeline[block.start] = TimelineExposure.drawing(
        frameId,
        length: block.length,
        // A TVPaint mark carries a colour, never which of the two marks it
        // is, so every one wears the mark an unnamed drawing wears — the
        // pick in Preferences ▸ Display, 🗣️F-489-Q1 (유저 2026-10-27
        // 「둘 다 따라간다」). ↩️Mark 1, the ○, with no choice
        // (I-130-csp-import-Q2 「모를 때는 ○마크1」); mark 2, the ● there
        // was before I-130, until then.
        breakdownMarks: {
          for (final offset in block.breakdownOffsets) offset: unnamedMark,
        },
      );
    }
    if (tvpNamesTypedAgain(typed).isNotEmpty) {
      typedNames[layerId] = typed;
    }

    // A layer with no blocks is a genuinely empty row in the project
    // file (nothing was hidden by an export option any more) — it keeps
    // its place in the stack and needs no warning.
    //
    // The behaviours are LIVE specs; their ghost exposures only exist
    // after [rederiveRunBehaviors] synthesizes them. An imported cut
    // never passes through a timeline edit, so the planner must run the
    // synthesis itself — H2 of the JSON era, resurfaced by 288: every H
    // layer wore its tag but held nothing.
    layers.add(
      rederiveRunBehaviors(
        Layer(
          id: layerId,
          name: source.name,
          frames: _celsOf(typed),
          timeline: _withTvpEdgeMarks(source, timeline),
          isVisible: source.visible,
          opacity: source.opacity,
          blendMode: _blendModeFor(source, warnings),
          kind: LayerKind.animation,
        ),
        // A cut that has not landed owes no のりしろ; if a transition crosses
        // where it lands, the repository's write derives the rest.
        drawnFrameCount: duration,
      ),
    );
  }

  // Folder membership fix-up: parents sit AFTER their members in the
  // bottom-first list, so their ids only exist now.
  for (var i = 0; i < parsed.layers.length; i++) {
    final parentIndex = parsed.layers[i].parentIndex;
    if (parentIndex >= 0 && parentIndex < layers.length) {
      layers[i] = layers[i].copyWith(folderId: layers[parentIndex].id);
    }
  }

  // Sound tracks (only the .tvpp reader supplies these): each becomes an
  // SE row whose one block starts where the track's offset lands and runs
  // to the cut's end — the reference links, playback clamps to the file.
  for (final track in parsed.audioTracks) {
    final layerId = mint.nextLayerId();
    final frameId = mint.nextFrameId(layerId);
    final startFrame = (track.offsetSeconds * parsed.frameRate)
        .round()
        .clamp(0, math.max(0, duration - 1))
        .toInt();
    if (track.muted) {
      warnings.add(
        ImportWarning(
          'tvpMuted',
          '{file}: the track was muted — its sound is linked all the same.',
          {'file': fileNameOfPath(track.filePath)},
        ),
      );
    }
    if (track.locked) {
      warnings.add(lockNotImported(fileNameOfPath(track.filePath)));
    }
    layers.add(
      Layer(
        id: layerId,
        name: fileNameOfPath(track.filePath),
        kind: LayerKind.se,
        frames: [Frame(id: frameId, duration: 1)],
        timeline: SplayTreeMap<int, TimelineExposure>.from({
          startFrame: TimelineExposure.drawing(
            frameId,
            length: math.max(1, duration - startFrame),
          ),
        }),
        audioClips: [
          AudioClip(
            filePath: track.filePath,
            frameId: frameId,
            gain: math.max(0, track.volume),
          ),
        ],
      ),
    );
  }

  final defaultCut = createDefaultCut(
    cutId: cutId,
    name: cutName ?? parsed.clipName,
    layerId: mint.nextLayerId(),
    canvasSize: canvasSize,
  );
  final cut = importedCut(
    defaultCut: defaultCut,
    layers: layers,
    duration: duration,
  ).copyWith(camera: camera);

  return TvpImportPlan(
    cut: cut,
    bakes: bakes,
    warnings: warnings,
    typedNames: typedNames,
  );
}

/// The cels [typed]'s drawings become, each called by the name the animator
/// typed for it — or nothing. Trustworthy now that the source is the
/// project file — its name table only lists NAMED instances (measured live:
/// an unnamed instance simply has no entry) — the deleted JSON door mixed
/// typed names with TVPaint's own counting in one field.
///
/// No picture is read yet, so a name typed again is another picture's
/// ([tvpCelsOfTypedNames]) till the bake says which are one
/// ([TvpImportPlan.typedNames]).
List<Frame> _celsOf(List<TvpTypedCel<FrameId>> typed) {
  final names = tvpCelsOfTypedNames(typed).names;
  return [
    for (final (:cel, name: _) in typed)
      Frame(id: cel, duration: 1, name: names[cel]),
  ];
}

/// TVPaint's edge behaviour as a live run edge. `none` stores nothing —
/// the absence of a behaviour IS none ([TimelineRunEdgeMode] has no such
/// member on purpose).
///
/// The behaviour is carried even when the layer already reaches the cut
/// end and has no free space to fill: Anicel rederives the ghosts on
/// every duration change, so keeping it is what makes a held BOOK layer
/// still hold after the cut is lengthened.
/// The marks go on the TIMELINE's first and last BLOCKS, not on the mint
/// order: a layer whose last block re-shows an earlier drawing (a repeat, or
/// a linked image) ends on a cel that was minted first, so `frames.last`
/// would name the wrong end of the run. (F-134: and a block is the one
/// address that cannot also mean an earlier block showing the same drawing.)
SplayTreeMap<int, TimelineExposure> _withTvpEdgeMarks(
  TvpLayer source,
  SplayTreeMap<int, TimelineExposure> timeline,
) {
  if (timeline.isEmpty) {
    return timeline;
  }
  TimelineRunEdgeMode? modeFor(TvpEdgeBehavior behavior) => switch (behavior) {
    TvpEdgeBehavior.none => null,
    TvpEdgeBehavior.hold => TimelineRunEdgeMode.hold,
    // Ping-pong has no Anicel mode; the parser already warned.
    TvpEdgeBehavior.repeat || TvpEdgeBehavior.pingPong =>
      TimelineRunEdgeMode.repeat,
  };

  final marked = SplayTreeMap<int, TimelineExposure>.of(timeline);
  final pre = modeFor(source.preBehavior);
  if (pre != null) {
    final first = marked.firstKey()!;
    marked[first] = marked[first]!.copyWith(
      startEdge: TimelineRunEdgeMark(mode: pre),
    );
  }
  final post = modeFor(source.postBehavior);
  if (post != null) {
    final last = marked.lastKey()!;
    marked[last] = marked[last]!.copyWith(
      endEdge: TimelineRunEdgeMark(mode: post),
    );
  }
  return marked;
}

/// The clip's camera as a [CutCamera].
///
/// **Played from the BAKED `positions`, not the authored `points`.**
/// TVPaint's own curve does not reach its keyframe values: in the
/// `edge_behaviors` fixture the key at frame 24 reads `y: 853.0` while the
/// baked curve TVPaint displayed ends at `y: 845.332`, and the first key's
/// value is only reached one frame late in `production_clip`. The animator
/// framed the move they SAW, so the baked curve is the truth and the keys
/// are a lossy summary of it.
///
/// So the keys stand where TVPaint's stand, each channel's on its own
/// frames ([TvpCamera.keyedOn], I-89 ⑦), each carrying the pose TVPaint
/// shows on its frame, and every way between two is TVPaint's ease as an
/// AE ease, as far as one plays it ([cutCameraOfFramePoses], the .clip
/// import's as well). TVPaint stretches its whole path a frame long — it
/// passes each key after the key's own frame, the last a whole frame late —
/// so a cut that runs on past the last key has one more key where the move
/// really stops. ↩️A key was kept wherever a straight line stopped playing
/// the bake: a slow start came in as many linear keys rather than two keys
/// and an ease.
///
/// `angle` arrives NEGATED — the two apps count rotation opposite ways.
/// See [_cameraPoseFor] for the measurement that settled it.
CutCamera planTvpCamera({
  required TvpCamera camera,
  required int frameCount,
}) {
  // `positions` is the gate: the .tvpp reader only bakes it when the
  // clip's `[cameradata]` carries authored keys.
  if (camera.positions.isEmpty) {
    return CutCamera.empty();
  }
  final byFrame = SplayTreeMap<int, CameraPose>();
  for (final pose in camera.positions) {
    // Poses number frames from 1, TVPaint-style.
    final index = pose.frame - 1;
    if (index < 0 || index >= frameCount) {
      continue;
    }
    byFrame.putIfAbsent(index, () => _cameraPoseFor(pose));
  }
  return cutCameraOfFramePoses(byFrame, keyedOn: camera.keyedOn);
}

/// One TVPaint pose in Anicel's terms. [CameraPose.center] is the view
/// centre in canvas coordinates and TVPaint's `x`/`y` is the same thing, and
/// [CameraPose.scale] is how large its rectangle stands, as TVPaint's is:
/// both are a straight copy.
///
/// 🚨The LAW (#965, re-measured 2026-08-27): the width the camera VIEWS
/// is `Camera.Width × scale` — the PROJECT camera rectangle resized by
/// TVPaint's zoom display. [CameraPose.scale] views `frameW × scale` canvas
/// pixels and the import frame IS `Camera.Width`, so the pose's own size
/// drops out entirely. And TVPaint joins that size straight between two keys,
/// as the app joins its own (its bake of `eased_camera` stands on it to the
/// last digit; joined as the picture's magnification it stood 35px off a
/// 2150px frame, 2026-12-23).
///
/// The pose's `sizeX`/`sizeY` do NOT participate. The JSON-era poses
/// (#965) carried the PROJECT camera there, which made `viewed =
/// sizeX × scale` read like the law; the FILE's `camerasizex` is the
/// CLIP CANVAS instead (288 stores 2339×1653 — dumped 2026-08-27), a
/// coordinate-space record, not the framing. #1270 read that field as
/// the framing and flipped the law to `viewed = sizeX / scale`,
/// "confirmed" against 2339 / 2.071 ≈ 1129px — a number derived from
/// the same wrong reading, never measured. The hands-on truth (user
/// screenshots, 08-27): TVPaint's blue rectangle on 288 coincides with
/// the layout paper's 撮影フレーム box, 960 × 2.071 ≈ 1988px wide, while
/// the import framed 1129px — half the paper, visibly too tight.
CameraPose _cameraPoseFor(TvpCameraPose pose) {
  return CameraPose(
    center: CanvasPoint(x: pose.x, y: pose.y),
    scale: pose.scale.isFinite && pose.scale > 0 ? pose.scale : 1.0,
    // NEGATED — the two apps count rotation opposite ways. Measured on
    // `eased_camera`: its angle runs 0° → -7.67° over frames 1-15 and the
    // camera RECTANGLE on TVPaint's canvas turns clockwise across that
    // stretch, so TVPaint's negative is a clockwise camera.
    // [CameraPose.rotationDegrees] turns the view clockwise on POSITIVE.
    // Copying the sign through would mirror every rotating move.
    rotationDegrees: pose.angleDegrees.isFinite ? -pose.angleDegrees : 0,
  );
}

/// TVPaint's blending-mode NAME — the converter's, in TVPaint's own
/// English — to Anicel's enum.
///
/// `Color` is TVPaint's NORMAL — not a hue/luminosity blend — and it is
/// what nearly every layer of every measured file carries. 🗣️A mode
/// Anicel has no formula for comes in as normal and the notice names it,
/// rather than picking a lookalike or growing a formula for it (유저
/// 2026-11-19, card F-621 ③: 「우리한테 없는 블렌드가 있으니 그런거
/// 구현하지말고 표준으로 들여도 문제없어. 메시지로 표시만 잘하면됨.」).
///
/// Darken Only / Lighten Only are the min and max every other app has —
/// TVPaint's Japanese picker calls them 比較(暗く) / 比較(明るく), Clip
/// Studio 比較(暗) / 比較(明). Shade and Light (暗くする / 明るくする) are
/// TVPaint's own and are not them.
///
/// ⚠️`Add` reads as [LayerBlendMode.glowAdd] because that is the formula it
/// has always drawn by: the plus of old, which turned out to be Clip
/// Studio's 加算(発光), not its 加算. Which one TVPaint's Add is has not been
/// measured (brush-fidelity-Q15) — this keeps the picture as it was.
LayerBlendMode _blendModeFor(TvpLayer source, List<ImportWarning> warnings) {
  final mode = switch (source.blendingMode) {
    'Color' => LayerBlendMode.normal,
    'Add' => LayerBlendMode.glowAdd,
    'Multiply' => LayerBlendMode.multiply,
    'Screen' => LayerBlendMode.screen,
    'Darken Only' => LayerBlendMode.darken,
    'Lighten Only' => LayerBlendMode.lighten,
    'Difference' => LayerBlendMode.difference,
    'Overlay' => LayerBlendMode.overlay,
    'Soft Light' => LayerBlendMode.softLight,
    'Hard Light' => LayerBlendMode.hardLight,
    'Burn' => LayerBlendMode.colorBurn,
    'Dodge' => LayerBlendMode.colorDodge,
    _ => null,
  };
  if (mode == null) {
    warnings.add(
      ImportWarning(
        'tvpBlend',
        '{name}: blending mode "{mode}" has no Anicel equivalent — imported '
        'as normal.',
        {'name': source.name, 'mode': source.blendingMode},
      ),
    );
    return LayerBlendMode.normal;
  }
  return mode;
}
