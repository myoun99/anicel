import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/se_name_tag.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/models/text_cel_style.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/services/camera_projection_matrix.dart';
import 'package:anicel/src/services/layer_pose_matrix.dart'
    show LayerPlacement;
import 'package:anicel/src/services/playback/cut_frame_composite_signature.dart'
    show SeNameTagRowSignature;
import 'package:anicel/src/services/se_name_tag_plan.dart';

/// The on-canvas SE name tag resolution (R5b, §6-z15): which rows show
/// what over the picture at a given cut frame — pure, so the editing
/// canvas, playback and export can't disagree.
///
/// The canvas and the camera frame are DELIBERATELY different sizes here
/// (the shipped defaults are 2340×1654 paper against a 1920×1080 camera):
/// a canvas-relative default sits perfectly visible while editing and is
/// clipped away in every framed surface, which is exactly the defect an
/// equal-size fixture cannot see.
void main() {
  const canvas = CanvasSize(width: 2340, height: 1654);
  const camera = CanvasSize(width: 1920, height: 1080);

  Layer seRow({
    required String id,
    required String name,
    String? seName,
    String? dialogue,
    int startFrame = 0,
    int length = 12,
    bool isVisible = true,
    SeNameTag? tag,
  }) {
    final frameId = FrameId('$id-cel');
    return Layer(
      id: LayerId(id),
      name: name,
      kind: LayerKind.se,
      isVisible: isVisible,
      seNameTag: tag,
      frames: [
        Frame(
          id: frameId,
          duration: length,
          name: dialogue,
          seName: seName,
        ),
      ],
      timeline: {startFrame: TimelineExposure.drawing(frameId, length: length)},
    );
  }

  /// The shot of a camera at rest over [canvas] — centred, zoom 1.
  final atRest = shotPlacement(
    CameraPose(
      center: CanvasPoint(x: canvas.width / 2, y: canvas.height / 2),
    ),
    camera,
  );

  List<ResolvedSeNameTag> resolve(List<Layer> rows, {int globalFrame = 0}) =>
      resolveSeNameTagsAt(
        trackSeLayers: rows,
        shown: (
          globalFrame: globalFrame,
          rate: ProjectFrameRate.fps24,
          cutId: const CutId('cut'),
        ),
        cameraFrame: camera,
        shot: atRest,
      );

  test('waves on a row run its tag by the project\'s clock', () {
    final row = seRow(id: 'se', name: 'S1', seName: 'A').copyWith(
      effects: [
        LayerEffect(id: const EffectId('e'), kind: EffectKind.waveWarp),
      ],
    );
    for (final (frame, phase) in [(0, 0), (6, -512), (11, -11 * 2048 / 24)]) {
      expect(
        resolve([row], globalFrame: frame)
            .single
            .effects
            .single
            .parameter('wavePhase'),
        phase,
        reason: '$frame',
      );
    }
  });

  test('a covered row shows the name and the dialogue as SEPARATE runs, and '
      'the stacked default lands INSIDE THE SHOT — the canvas is bigger '
      'than the frame, so a canvas-relative default would never reach the '
      'video', () {
    final tags = resolve([
      seRow(id: 's1', name: 'S1', seName: 'タモツ', dialogue: 'おはよう'),
      seRow(id: 's2', name: 'S2', seName: 'ユキ', dialogue: 'うん'),
    ], globalFrame: 3);

    // R5 #7: two runs, not one `[name] line` string — the name lives in
    // the box and the dialogue hangs beside it with its own ink.
    expect(tags.map((tag) => tag.content.text), ['タモツ', 'ユキ']);
    expect(tags.map((tag) => tag.line?.text), ['おはよう', 'うん']);
    expect(tags.first.layerId, 's1');

    // A tag's position is the shot's own (I-67-Q1): inside the frame by
    // what it is, wherever the shot lies on the canvas.
    for (final tag in tags) {
      final position = tag.content.position!;
      expect(
        position.dx,
        inInclusiveRange(0, camera.width),
        reason: 'inside the shot horizontally',
      );
      expect(
        position.dy,
        inInclusiveRange(0, camera.height),
        reason:
            'inside the shot vertically — the defect that shipped tags '
            'to an editing canvas and an empty MP4',
      );
    }

    expect(tags.first.content.style, SeNameTag.defaultStyle);
    expect(
      tags.first.content.style.backgroundColor,
      0xFFC95C5C,
      reason: 'the アフレコ red box',
    );
    expect(
      tags.first.widthBudget,
      lessThanOrEqualTo(camera.width),
      reason: 'a long line shrinks to the shot, never runs off it',
    );
  });

  // The `rowOffset` stacking test went with the stacked default: nothing
  // shifts per row or per track any more, so there is no offset to pin —
  // and the parameter went after it (2026-10-01), still passed and read by
  // nobody.

  test('a block with no writing at all shows nothing', () {
    expect(
      resolve([seRow(id: 's1', name: 'S1')]),
      isEmpty,
      reason: 'an empty red box says less than nothing',
    );
  });

  test('the row EYE is the display switch (muted stays the sound gate)', () {
    expect(
      resolve([seRow(id: 's1', name: 'S1', seName: 'タモツ', isVisible: false)]),
      isEmpty,
    );
    expect(resolve([seRow(id: 's1', name: 'S1', seName: 'タモツ')]), hasLength(1));
  });

  // ↩️This passed a cut's start and a frame of the cut, which the function
  // added: where a cut's frames stand on the track is the caller's to say
  // (I-73-ol-index-space).
  test('SE rows key on the TRACK-GLOBAL axis: a block shows over the '
      'frames of the track it covers, and nowhere else', () {
    final rows = [
      // Global frames 20..32.
      seRow(id: 's1', name: 'S1', seName: 'タモツ', startFrame: 20, length: 12),
    ];
    expect(resolve(rows, globalFrame: 24), hasLength(1));
    expect(resolve(rows, globalFrame: 20), hasLength(1));
    expect(resolve(rows, globalFrame: 19), isEmpty, reason: 'before it');
    expect(resolve(rows, globalFrame: 32), isEmpty, reason: 'past it');
    expect(resolve(rows, globalFrame: -1), isEmpty);
  });

  /// Where [tag]'s own point — its name box's centre — lies in its shot.
  CanvasPoint inTheShot(ResolvedSeNameTag tag) => tag.inShot.apply(
    CanvasPoint(x: tag.content.position!.dx, y: tag.content.position!.dy),
  );

  // R5 #7 (user, 2026-08-09): the tag has no position of its own, and rows
  // get no per-row default. Every tag starts at the centre and the SE
  // row's TRANSFORM moves it — one rule, no exception per row. I-67-Q1
  // (user, 2026-10-10): the SHOT's centre — the transform is the shot's.
  test('an untouched row puts its tag at the SHOT\'S CENTRE, and so does '
      'every other row — a camera at rest lays it on the canvas centre', () {
    final tags = resolve([
      seRow(id: 's1', name: 'S1', seName: 'タモツ'),
      seRow(id: 's2', name: 'S2', seName: 'ユキ'),
    ]);
    final centre = Offset(camera.width / 2, camera.height / 2);
    expect(tags.map((tag) => tag.content.position), [centre, centre]);
    expect(
      atRest.apply(CanvasPoint(x: centre.dx, y: centre.dy)),
      CanvasPoint(x: canvas.width / 2, y: canvas.height / 2),
    );
  });

  test('every tag carries the shot it stands in', () {
    final tags = resolve([
      seRow(id: 's1', name: 'S1', seName: 'タモツ'),
      seRow(id: 's2', name: 'S2', seName: 'ユキ'),
    ]);
    expect(tags.map((tag) => tag.shot), [atRest, atRest]);
  });

  test('the row\'s TRANSFORM is what moves it', () {
    final moved = seRow(id: 's1', name: 'S1', seName: 'タモツ').copyWith(
      transformTrack: TransformTrack.empty().copyWith(
        position: PropertyTrack<CanvasPoint>().withKey(
          0,
          CanvasPoint(x: 400, y: 900),
        ),
      ),
    );
    expect(inTheShot(resolve([moved]).single), CanvasPoint(x: 400, y: 900));
  });

  test('🎯its scale, turn and anchor lay the tag as a layer\'s lay its '
      'picture, and its opacity is the tag\'s (F-387)', () {
    final centre = CanvasPoint(x: camera.width / 2, y: camera.height / 2);
    final posed = seRow(id: 's1', name: 'S1', seName: 'タモツ').copyWith(
      transformTrack: TransformTrack.empty().copyWith(
        // The anchor 10 to the right of the tag: the tag hangs off it.
        anchorPoint: PropertyTrack<CanvasPoint>().withKey(
          0,
          CanvasPoint(x: centre.x + 10, y: centre.y),
        ),
        scale: PropertyTrack<CanvasPoint>().withKey(
          0,
          CanvasPoint(x: 2, y: 2),
        ),
        rotation: PropertyTrack<double>().withKey(0, 90),
        opacity: PropertyTrack<double>().withKey(0, 0.5),
      ),
    );
    final tag = resolve([posed]).single;

    final landed = inTheShot(tag);
    const why =
        '10 to the left of the anchor, doubled and turned a quarter '
        'clockwise about it: 20 above the position';
    expect(landed.x, closeTo(centre.x, 1e-9), reason: why);
    expect(landed.y, closeTo(centre.y - 20, 1e-9), reason: why);
    expect(tag.opacity, 0.5);
    expect(
      tag.placement,
      tag.shot.compose(tag.inShot),
      reason: 'laid in the shot, the shot on the canvas',
    );
  });

  // 🗣️audio-fx-grows-like-the-pros-Q5 (유저 2026-11-17): 「이름표 전체를
  // 끈다」. ↩️It bypassed the tag's pose and its animated opacity alone,
  // the tag still drawn (F-387), till the transform fx was folded into the
  // name tag fx (-Q3) and its switch with it.
  test('🎯its name tag fx switched off draws no tag at all; on, the tag '
      'stands where its pose puts it', () {
    final off = seRow(id: 's1', name: 'S1', seName: 'タモツ').copyWith(
      opacity: 0.8,
      transformEnabled: false,
      transformTrack: TransformTrack.empty().copyWith(
        position: PropertyTrack<CanvasPoint>().withKey(
          0,
          CanvasPoint(x: 400, y: 900),
        ),
        opacity: PropertyTrack<double>().withKey(0, 0.5),
      ),
    );
    expect(resolve([off]), isEmpty);
    final on = resolve([off.copyWith(transformEnabled: true)]).single;
    expect(inTheShot(on), CanvasPoint(x: 400, y: 900), reason: 'on, it is');
    expect(on.opacity, closeTo(0.4, 1e-9));
  });

  test('🎯its effect chain is the row\'s, each effect by its own switch '
      '(F-387) — its blend is not (F-387-Q5)', () {
    final dressed = seRow(id: 's1', name: 'S1', seName: 'タモツ').copyWith(
      blendMode: LayerBlendMode.multiply,
      effects: [
        LayerEffect(
          id: const EffectId('blur'),
          kind: EffectKind.blur,
          parameters: {'blurriness': EffectParameter(value: 4)},
        ),
        LayerEffect(
          id: const EffectId('off'),
          kind: EffectKind.blur,
          enabled: false,
          parameters: {'blurriness': EffectParameter(value: 9)},
        ),
      ],
    );
    final tag = resolve([dressed]).single;
    final plain = resolve([seRow(id: 's1', name: 'S1', seName: 'タモツ')]);

    expect(tag.effects, hasLength(1), reason: 'the switched-off one drops');
    expect(tag.effects.single.parameter('blurriness'), 4);
    // The effects change what is drawn, so the frame's picture is keyed by
    // them …
    expect(
      SeNameTagRowSignature(
        resolve([dressed.copyWith(blendMode: LayerBlendMode.normal)]).single,
      ),
      isNot(SeNameTagRowSignature(plain.single)),
    );
    // … the blend does not: the tag is laid normal whatever the row's is.
    expect(
      SeNameTagRowSignature(
        resolve([dressed.copyWith(effects: const [])]).single,
      ),
      SeNameTagRowSignature(plain.single),
    );
  });

  test('a style-only tag round-trips and never places', () {
    const styleOnly = SeNameTag(style: TextCelStyle(fontSize: 20));
    final styled = resolve([
      seRow(id: 's1', name: 'S1', seName: 'タモツ', tag: styleOnly),
    ]);
    expect(styled.single.content.style.fontSize, 20);
    expect(SeNameTag.fromJson(styleOnly.toJson()), styleOnly);
    expect(
      styled.single.content.position,
      Offset(camera.width / 2, camera.height / 2),
    );
  });

  // The frame's picture is keyed by its tags (SeNameTagRowSignature), so a
  // tag is the value of all it lays.
  test('a tag is the tag of what it holds: the same where each is, another '
      'where any one is', () {
    const content = TextCelContent(
      text: 'タモツ',
      style: SeNameTag.defaultStyle,
    );
    ResolvedSeNameTag tag({
      String layerId = 's1',
      TextCelContent content = content,
      double widthBudget = 400,
      LayerPlacement shot = const LayerPlacement.identity(),
      LayerPlacement inShot = const LayerPlacement.identity(),
      double opacity = 1,
      List<ResolvedLayerEffect> effects = const [],
      TextCelContent? line,
      TextCelContent? delivery,
      Offset heldBy = const Offset(0.5, 0.5),
    }) => ResolvedSeNameTag(
      layerId: layerId,
      content: content,
      widthBudget: widthBudget,
      shot: shot,
      inShot: inShot,
      opacity: opacity,
      effects: effects,
      line: line,
      delivery: delivery,
      heldBy: heldBy,
    );
    const moved = LayerPlacement(1, 0, 0, 1, 3, 0);
    const words = TextCelContent(
      text: 'おはよう',
      style: SeNameTag.defaultLineStyle,
    );

    expect(tag(), tag());
    expect(tag().hashCode, tag().hashCode);
    for (final (what, other) in [
      ('its row', tag(layerId: 's2')),
      ('its name', tag(content: content.copyWith(text: 'ヒロシ'))),
      ('its width', tag(widthBudget: 300)),
      ('its shot', tag(shot: moved)),
      ('where it stands in its shot', tag(inShot: moved)),
      ('its strength', tag(opacity: 0.5)),
      (
        'its chain',
        tag(
          effects: [
            ResolvedLayerEffect(kind: EffectKind.blur, values: const [4, 0, 0]),
          ],
        ),
      ),
      ('its line', tag(line: words)),
      ('its delivery', tag(delivery: words)),
      ('the point it is held by', tag(heldBy: const Offset(1, 0))),
    ]) {
      expect(other, isNot(tag()), reason: what);
    }

    expect(
      tag(shot: moved, heldBy: const Offset(1, 0)).inItsShot,
      tag(heldBy: const Offset(1, 0)),
      reason: 'in its shot it is the same tag, held by the same point',
    );
  });
}
