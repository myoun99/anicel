import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/color_matrix.dart' show layerColorMatrix;
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_overrides.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/fx_basis.dart';
import 'package:anicel/src/models/import/import_warning.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/layer_section_defaults.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_matte.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/camera_pose_resolver.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/export/ae_effects.dart' show aeWholeAlpha;
import 'package:anicel/src/services/export/ae_script.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/project_repository.dart';
import 'package:anicel/src/ui/export/ae_script_plan.dart';
import 'package:anicel/src/ui/export/export_cel_group_plan.dart';

import '../../helpers/every_frame_drawn.dart';

void main() {
  const key = LayerMark(process: LayerProcess.key);
  const canvas = CanvasSize(width: 8, height: 8);

  /// Row [row]'s cel [name] — its id the row's own.
  Frame frame(String row, String name) =>
      Frame(
        id: FrameId('$row-$name'),
        duration: 1,
        name: name,
      );

  /// A key row whose [blocks] show its cels: start → (cel, length).
  Layer row(
    String id, {
    required Map<int, (String, int)> blocks,
    String? folder,
    TransformTrack? transformTrack,
    LayerBlendMode blend = LayerBlendMode.normal,
  }) => Layer(
    id: LayerId(id),
    name: id.toUpperCase(),
    mark: key,
    frames: [
      for (final cel in {for (final (cel, _) in blocks.values) cel})
        frame(id, cel),
    ],
    timeline: {
      for (final MapEntry(key: start, value: (cel, length)) in blocks.entries)
        start: TimelineExposure.drawing(
          FrameId('$id-$cel'),
          length: length,
        ),
    },
    folderId: folder == null ? null : LayerId(folder),
    transformTrack: transformTrack,
    blendMode: blend,
  );

  Layer folder(
    String id, {
    LayerBlendMode blend = LayerBlendMode.passThrough,
    TransformTrack? transformTrack,
  }) => createFolderLayer(id: LayerId(id), name: id.toUpperCase()).copyWith(
    blendMode: blend,
    transformTrack: transformTrack,
  );

  Project projectWith(List<Layer> layers, {int duration = 6}) => Project(
    id: const ProjectId('project'),
    name: 'Project',
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'Track',
        cuts: [
          Cut(
            id: const CutId('cut'),
            name: 'C1',
            duration: duration,
            canvasSize: canvas,
            layers: [...layers, createCameraLayer(cutId: const CutId('cut'))],
          ),
        ],
      ),
    ],
    createdAt: DateTime.utc(2026),
  );

  /// [project]'s cels as the tab writes them.
  AeCelPlan planOf(Project project) => AeCelPlan.of(
    project,
    buildExportCelGroupPlan(
      project: project,
      activeCutId: project.tracks.first.cuts.first.id,
      drawn: everyFrameDrawn,
      spec: const AeScriptExportSpec().written,
      overrides: project.exportOverrides,
    ),
  );

  List<AeComp> compsIn(
    Project project, {
    CameraPose Function(Cut cut, int frame)? cameraPoseAt,
    String? sound,
    String? cameraPath,
  }) => aeCompsOf(
    project: project,
    plan: planOf(project),
    camera: (
      poseOf:
          cameraPoseAt ??
          (_, _) => CameraPose(center: CanvasPoint(x: 4, y: 4)),
      frameSize: const CanvasSize(width: 4, height: 2),
    ),
    runOf: (cut) =>
        (frames: cut.duration, sound: sound, cameraPath: cameraPath),
  );

  List<AeComp> compsOf(
    List<Layer> layers, {
    int duration = 6,
    CameraPose Function(Cut cut, int frame)? cameraPoseAt,
    String? sound,
    String? cameraPath,
  }) => compsIn(
    projectWith(layers, duration: duration),
    cameraPoseAt: cameraPoseAt,
    sound: sound,
    cameraPath: cameraPath,
  );

  AeComp compNamed(List<AeComp> comps, String name) =>
      comps.singleWhere((comp) => comp.name == name);

  /// The path of the cel [layer], a row's, shows at [frame] of its comp —
  /// null where it shows none.
  String? pathAt(AeLayer layer, int frame) {
    final at = layer.timeRemap.lastWhere((hold) => hold.frame <= frame).source;
    return [
      for (final cel in (layer.source as AeCompSource).comp.layers)
        if (cel.source case AeStill(:final path, frame: final shown)
            when shown == at)
          path,
    ].firstOrNull;
  }

  AeLayer layerNamed(AeComp comp, String name) =>
      comp.layers.singleWhere((layer) => layer.name == name);

  test('a cut is a canvas comp inside a camera comp, after the cel comps it '
      'shows', () {
    final comps = compsOf([
      row('a', blocks: {0: ('1', 2)}),
    ]);
    expect([for (final comp in comps) comp.name], [
      'A cels',
      'C1 canvas',
      'C1',
    ]);
    final canvasComp = compNamed(comps, 'C1 canvas');
    expect((canvasComp.width, canvasComp.height, canvasComp.frames), (8, 8, 6));
    final camera = compNamed(comps, 'C1');
    expect((camera.width, camera.height, camera.frames), (4, 2, 6));
    expect(
      (camera.layers.single.source as AeCompSource).comp,
      same(canvasComp),
    );
  });

  test('a row is ONE layer: its cels a frame each, held where its blocks '
      'show them — and nothing where none does', () {
    final comps = compsOf([
      row('a', blocks: {0: ('1', 2), 3: ('2', 2)}),
    ]);
    final bank = compNamed(comps, 'A cels');
    expect(bank.frames, 3, reason: 'two cels and an empty frame');
    expect([
      for (final layer in bank.layers) (layer.source as AeStill).frame,
    ], [0, 1]);
    final a = layerNamed(compNamed(comps, 'C1 canvas'), 'A');
    expect((a.source as AeCompSource).comp, same(bank));
    expect(a.timeRemap, [
      (frame: 0, source: 0),
      (frame: 2, source: 2),
      (frame: 3, source: 1),
      (frame: 5, source: 2),
    ]);
  });

  test('a row\'s transform is its own pose, AE\'s values', () {
    final comps = compsOf([
      row(
        'a',
        blocks: {0: ('1', 6)},
        transformTrack: TransformTrack(
          keyframes: {
            0: TransformPose(
              center: CanvasPoint(x: 2, y: 3),
              scaleX: 2,
              scaleY: 0.5,
              rotationDegrees: 30,
            ),
          },
        ),
      ),
    ]);
    final transform = layerNamed(compNamed(comps, 'C1 canvas'), 'A')
        .transform!;
    expect(transform.anchor.value, [4, 4], reason: 'the canvas centre');
    expect(transform.position.value, [2, 3]);
    expect(transform.scale.value, [200, 50]);
    expect(transform.rotation.value, [30]);
    expect(transform.opacity.value, [100]);
  });

  test('a pose that moves is a value a frame', () {
    final comps = compsOf([
      row(
        'a',
        blocks: {0: ('1', 6)},
        transformTrack: TransformTrack(
          keyframes: {
            0: TransformPose(center: CanvasPoint(x: 0, y: 4)),
            5: TransformPose(center: CanvasPoint(x: 5, y: 4)),
          },
        ),
      ),
    ]);
    final position = layerNamed(compNamed(comps, 'C1 canvas'), 'A')
        .transform!
        .position;
    expect(position.frames, hasLength(6));
    expect(position.frames!.first, [0, 4]);
    expect(position.frames!.last, [5, 4]);
  });

  test('a folder that passes its rows through is a null they hang on, on '
      'which its pose stands', () {
    final comps = compsOf([
      row('a', blocks: {0: ('1', 6)}, folder: 'f'),
      folder(
        'f',
        transformTrack: TransformTrack(
          keyframes: {
            0: TransformPose(
              center: CanvasPoint(x: 1, y: 1),
              scaleX: 3,
            ),
          },
        ),
      ),
    ]);
    final canvasComp = compNamed(comps, 'C1 canvas');
    final f = layerNamed(canvasComp, 'F');
    expect(f.source, isA<AeNullSource>());
    expect(f.transform!.scale.value, [300, 100]);
    expect(f.transform!.position.value, [1, 1]);
    expect(layerNamed(canvasComp, 'A').parent, same(f));
    expect(
      canvasComp.layers.indexOf(f),
      lessThan(canvasComp.layers.indexOf(layerNamed(canvasComp, 'A'))),
      reason: 'a parent is made before what hangs on it',
    );
  });

  test('a folder the app composites as one picture is a comp of its own, '
      'at its blend', () {
    final comps = compsOf([
      row('b', blocks: {0: ('1', 6)}),
      row('a', blocks: {0: ('1', 6)}, folder: 'm'),
      folder('m', blend: LayerBlendMode.multiply),
    ]);
    final canvasComp = compNamed(comps, 'C1 canvas');
    expect([for (final layer in canvasComp.layers) layer.name], ['B', 'M']);
    final m = layerNamed(canvasComp, 'M');
    expect(m.blend, LayerBlendMode.multiply);
    final inner = (m.source as AeCompSource).comp;
    expect(inner.tucked, isTrue);
    expect([for (final layer in inner.layers) layer.name], ['A']);
    expect(
      comps.indexOf(inner),
      lessThan(comps.indexOf(canvasComp)),
      reason: 'a comp is made before the comp that shows it',
    );
  });

  test('a layer is off where the app does not show its row — under a '
      'folder switched off as well as by its own eye', () {
    final comps = compsOf([
      row('a', blocks: {0: ('1', 6)}, folder: 'f'),
      folder('f').copyWith(isVisible: false),
      row('b', blocks: {0: ('1', 6)}),
      row('c', blocks: {0: ('1', 6)}).copyWith(isVisible: false),
    ]);
    final canvasComp = compNamed(comps, 'C1 canvas');
    expect(layerNamed(canvasComp, 'A').enabled, isFalse);
    expect(layerNamed(canvasComp, 'B').enabled, isTrue);
    expect(layerNamed(canvasComp, 'C').enabled, isFalse);
  });

  test('the camera comp looks at the canvas where the camera stands', () {
    final comps = compsOf(
      [
        row('a', blocks: {0: ('1', 6)}),
      ],
      cameraPoseAt: (_, frame) => CameraPose(
        center: CanvasPoint(x: 2.0 + frame, y: 4),
        scale: 0.5,
        rotationDegrees: 10,
      ),
    );
    final look = compNamed(comps, 'C1').layers.single.transform!;
    expect(look.anchor.frames!.first, [2, 4]);
    expect(look.anchor.frames!.last, [7, 4]);
    expect(look.position.value, [2, 1], reason: 'the camera comp\'s centre');
    expect(look.scale.value, [200, 200]);
    expect(look.rotation.value, [-10]);
  });

  // 🐛card a-straight-zoom-leaves-for-after-effects-with-a-key-on-every-frame
  // (검증/서피스 2026-12-24): the public build wrote these two keys, and the
  // one that keys a frame's size twenty-four.
  test('a straight zoom an older build saved leaves on its own two '
      'keys', () async {
    final opened = await const AnicelFileService().open(
      filePath:
          'test/fixtures/public_files/carried_up/'
          'anicel_v44_camera_scales.anicel',
    );

    /// What the camera of the cut [id] keys its zoom on, and at what.
    String scaleOf(String id) {
      final saved = opened.project.tracks.first.cuts.singleWhere(
        (cut) => cut.id.value == id,
      );
      final comps = compsOf(
        [
          row('a', blocks: {0: ('1', saved.duration)}),
        ],
        duration: saved.duration,
        cameraPoseAt: (_, frame) => resolveCameraPoseAt(
          camera: saved.camera,
          canvasSize: saved.canvasSize,
          frameIndex: frame,
        ),
      );
      final script = writeAeScript(
        AeScript(name: 'Work', rate: ProjectFrameRate.fps24, comps: comps),
      );
      return RegExp(
        r'keys\(L\[0\], \["ADBE Transform Group", "ADBE Scale"\], (.*)\);',
      ).firstMatch(script)!.group(1)!;
    }

    expect(scaleOf('straight-200'), '[0, 23], [[100, 100], [200, 200]]');
    expect(scaleOf('straight-50'), '[0, 23], [[100, 100], [50, 50]]');
  });

  test('a cut with a sound is heard in its camera comp, under the picture, '
      'from its start', () {
    final comps = compsOf([
      row('a', blocks: {0: ('1', 6)}),
    ], sound: 'C1.wav');
    final camera = compNamed(comps, 'C1');
    expect([for (final layer in camera.layers) layer.name], [
      'C1.wav',
      'C1 canvas',
    ]);
    expect((camera.layers.first.source as AeSound).path, 'C1.wav');
    expect(
      compsOf([
        row('a', blocks: {0: ('1', 6)}),
      ]).last.layers.map((layer) => layer.source),
      everyElement(isNot(isA<AeSound>())),
      reason: 'a cut that sounds nothing has no sound layer',
    );
  });

  test('a direction row is a guide of the canvas comp — seen, never '
      'rendered — the other rows are not', () {
    final comps = compsOf([
      row('a', blocks: {0: ('1', 6)}),
      row('d', blocks: {0: ('1', 3)}).copyWith(kind: LayerKind.instruction),
    ]);
    final canvasComp = compNamed(comps, 'C1 canvas');
    expect(layerNamed(canvasComp, 'D').guide, isTrue);
    expect(layerNamed(canvasComp, 'A').guide, isFalse);
  });

  test('a cut\'s camera path is a guide over its whole canvas comp, on top',
      () {
    final comps = compsOf([
      row('a', blocks: {0: ('1', 6)}),
    ], cameraPath: 'C1_camera.png');
    final path = compNamed(comps, 'C1 canvas').layers.last;
    expect(path.guide, isTrue);
    final still = path.source as AeStill;
    expect((still.path, still.frame, still.length), ('C1_camera.png', 0, 6));
    expect(
      compNamed(compsOf([
        row('a', blocks: {0: ('1', 6)}),
      ]), 'C1 canvas').layers.map((layer) => layer.guide),
      everyElement(isFalse),
      reason: 'a cut with no path has no guide of it',
    );
  });

  LayerEffect blurOf(double blurriness) => LayerEffect(
    id: const EffectId('blur'),
    kind: EffectKind.blur,
    parameters: {'blurriness': EffectParameter(value: blurriness)},
  );

  test('a row\'s effects are After Effects\' nearest on its layer — the '
      'chain the row wears (Q5)', () {
    final comps = compsOf([
      row('a', blocks: {0: ('1', 6)}).copyWith(effects: [blurOf(10)]),
    ]);
    final effects = layerNamed(compNamed(comps, 'C1 canvas'), 'A').effects;
    expect(effects.map((effect) => effect.matchName), ['ADBE Box Blur2']);
  });

  test('🎯a value that goes by an expression leaves as it shows, frame by '
      'frame — After Effects throws a wiggle of its own', () {
    PropertyTrack<double> keyed(
      Map<int, double> keys, [
      String? said,
    ]) => PropertyTrack<double>(
      keys: {
        for (final MapEntry(:key, :value) in keys.entries)
          key: PropertyKey(value),
      },
      expression: said == null ? null : ValueExpression(said, seed: 7),
    );
    AeLayer written(
      PropertyTrack<double> turn,
      PropertyTrack<double> blurs,
    ) => layerNamed(
      compNamed(
        compsIn(
          ProjectRepository(
            initialProject: projectWith([
              row(
                'a',
                blocks: {0: ('1', 6)},
                transformTrack: TransformTrack.empty().copyWith(
                  rotation: turn,
                ),
              ).copyWith(
                effects: [
                  LayerEffect(
                    id: const EffectId('blur'),
                    kind: EffectKind.blur,
                    parameters: {
                      'blurriness': EffectParameter(value: 10, track: blurs),
                    },
                  ),
                ],
              ),
            ]),
          ).requireProject(),
        ),
        'C1 canvas',
      ),
      'A',
    );
    final byWords = written(
      keyed({0: 0, 2: 10}, 'value * 3 - 1'),
      keyed({0: 20}, 'value + wiggle(8, 6)'),
    );
    final blurs = byWords.effects.single.values.values.where(
      (channel) => channel.frames != null,
    );
    expect(byWords.transform!.rotation.frames, [
      for (final turned in [-1, 14, 29, 29, 29, 29]) [turned],
    ]);
    expect(
      {for (final [blur] in blurs.single.frames!) blur},
      hasLength(6),
      reason: 'thrown anew each frame',
    );
  });

  test('an effect in a folder is switched as the two are, and no folder is '
      'written', () {
    List<(String, bool)> written({required bool on}) => [
      for (final effect in layerNamed(
        compNamed(
          compsOf([
            row('a', blocks: {0: ('1', 6)}).copyWith(
              effects: [
                LayerEffect(
                  id: const EffectId('f'),
                  kind: EffectKind.folder,
                  enabled: on,
                ),
                blurOf(10).copyWith(folderId: const EffectId('f')),
              ],
            ),
          ]),
          'C1 canvas',
        ),
        'A',
      ).effects)
        (effect.matchName, effect.enabled),
    ];
    expect(written(on: true), [('ADBE Box Blur2', true)]);
    expect(written(on: false), [('ADBE Box Blur2', false)]);
  });

  test('waves a row\'s blocks hold stand where the project\'s clock has '
      'them', () {
    final waves = row('a', blocks: {0: ('1', 3), 3: ('2', 3)}).copyWith(
      effects: [
        LayerEffect(
          id: const EffectId('waves'),
          kind: EffectKind.waveWarp,
          basis: FxBasis.block,
        ),
      ],
    );
    final comps = compsIn(
      projectWith([waves]).copyWith(
        frameRate: const ProjectFrameRate.integer(12),
      ),
    );
    final effect = layerNamed(
      compNamed(comps, 'C1 canvas'),
      'A',
    ).effects.single;
    // A quarter of a second in, a quarter of a turn.
    expect(effect.values['ADBE Wave Warp-0007']!.frames!.last, [-90]);
  });

  // a-row-shows-in-one-colour: After Effects' Tint is the app's layer
  // colour — black mapped to one colour, white to another — and stands
  // after the layer's other effects, as the app lays it — handed the picture
  // in the app's grey: the Tint's own weighs a colour otherwise
  // (a-layer-colour-leaves-for-after-effects-as-it-shows).
  test('the colour a row shows in is a Tint, the last effect of its layer '
      '— a folder\'s its comp\'s; off, none', () {
    const color = LayerColor(main: 0xFFFF0000, sub: 0xFF0000FF);
    final comps = compsOf([
      row('a', blocks: {0: ('1', 6)}, folder: 'f').copyWith(
        effects: [blurOf(10)],
        layerColor: color,
      ),
      folder('f').copyWith(layerColor: color),
      row('b', blocks: {0: ('1', 6)}).copyWith(
        layerColor: color.copyWith(isOn: false),
      ),
    ]);
    List<String> effectsOf(String comp, String layer) => [
      for (final effect in layerNamed(compNamed(comps, comp), layer).effects)
        effect.matchName,
    ];

    const grey = 'ADBE CHANNEL MIXER';
    expect(effectsOf('F', 'A'), ['ADBE Box Blur2', grey, 'ADBE Tint']);
    expect(effectsOf('C1 canvas', 'F'), [grey, 'ADBE Tint']);
    expect(effectsOf('C1 canvas', 'B'), isEmpty);
    final [mixer, tint] = layerNamed(
      compNamed(comps, 'C1 canvas'),
      'F',
    ).effects;
    Map<String, Object?> valuesOf(AeEffect effect) => {
      for (final entry in effect.values.entries) entry.key: entry.value.value,
    };
    expect(valuesOf(tint), {
      'ADBE Tint-0001': [1, 0, 0, 1],
      'ADBE Tint-0002': [0, 0, 1, 1],
      'ADBE Tint-0003': [100],
    });
    // The weights the screen's own matrix reads, in per cents.
    final screen = layerColorMatrix(main: color.main, sub: color.sub);
    expect(valuesOf(mixer), {
      'ADBE CHANNEL MIXER-0001': [closeTo(-screen[0] * 100, 1e-6)],
      'ADBE CHANNEL MIXER-0002': [closeTo(-screen[1] * 100, 1e-6)],
      'ADBE CHANNEL MIXER-0003': [closeTo(-screen[2] * 100, 1e-6)],
      'ADBE CHANNEL MIXER-0013': [1],
    });
  });

  /// A row riding [base], its cels [base]'s own of the same names.
  Layer riding(String id, Layer base) => Layer(
    id: LayerId(id),
    name: id.toUpperCase(),
    mark: key,
    frames: [
      for (final cel in base.frames) frame(id, cel.name!),
    ],
    attachedToLayerId: base.id,
    baseFrameLinks: {
      for (final cel in base.frames) cel.id: FrameId('$id-${cel.name}'),
    },
  );

  /// What each file [project]'s run writes holds: its rows, each with the
  /// colour it would be drawn in.
  Map<String, List<(String, LayerColor?)>> filesOf(Project project) => {
    for (final cel in planOf(project).writtenCels)
      cel.fileName: [
        for (final row in cel.members) (row.name, row.layerColor),
      ],
  };

  /// Two cuts, C1 and C2, linked row by row: the rows of each by the ids
  /// `c1-a` and `c2-a`.
  Project pairOf(List<Layer> first, List<Layer> second) {
    const track = TrackId('track');
    final cuts = [
      for (final (id, layers) in [('c1', first), ('c2', second)])
        Cut(
          id: CutId(id),
          name: id.toUpperCase(),
          duration: 2,
          canvasSize: canvas,
          layers: [...layers, createCameraLayer(cutId: CutId(id))],
        ),
    ];
    return Project(
      id: const ProjectId('project'),
      name: 'Project',
      tracks: [Track(id: track, name: 'Track', cuts: cuts)],
      createdAt: DateTime.utc(2026),
      linkRegistry: LayerLinkRegistry(
        groups: [
          for (final (at, row) in first.indexed)
            LayerLinkGroup(
              id: 'group-$at',
              members: [
                for (final (cut, layer) in [('c1', row), ('c2', second[at])])
                  LayerLinkMember(
                    trackId: track,
                    cutId: CutId(cut),
                    layerId: layer.id,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  // 검증 2026-12-23 (69 cells beside the app's): the colour was in the cel
  // and on the layer both, and After Effects laid it twice.
  group('a row in a colour', () {
    const red = LayerColor(main: 0xFFFF0000);
    const blue = LayerColor(main: 0xFF0000FF);

    List<String> namesOf(AeLayer layer) => [
      for (final effect in layer.effects) effect.matchName,
    ];

    const tinted = ['ADBE CHANNEL MIXER', 'ADBE Tint'];

    test('🎯goes out as it is drawn: no cel holds the colour its layer '
        'lays', () {
      final a = row('a', blocks: {0: ('1', 2), 2: ('2', 2)});
      expect(filesOf(projectWith([a.copyWith(layerColor: red)])), {
        'A1.png': [('A', null)],
        'A2.png': [('A', null)],
      });
    });

    test('🎯is laid a row each where another rides it, each in its own '
        'colour, over the base\'s chain, in its own blend', () {
      final base = row('a', blocks: {0: ('1', 2), 3: ('2', 2)}).copyWith(
        effects: [blurOf(10)],
        layerColor: red,
      );
      final rows = [
        base,
        riding('s', base).copyWith(blendMode: LayerBlendMode.multiply),
        riding('t', base).copyWith(layerColor: blue, isVisible: false),
      ];
      expect(filesOf(projectWith(rows)), {
        'A1.png': [('A', null)],
        'A1_S.png': [('S', null)],
        'A1_T.png': [('T', null)],
        'A2.png': [('A', null)],
        'A2_S.png': [('S', null)],
        'A2_T.png': [('T', null)],
      });

      final comps = compsOf(rows);
      final canvas = compNamed(comps, 'C1 canvas');
      expect(
        [for (final layer in canvas.layers) layer.name],
        ['A', 'S', 'T'],
      );
      final [a, s, t] = canvas.layers;
      const blur = 'ADBE Box Blur2';
      expect(namesOf(a), [blur, ...tinted]);
      expect(namesOf(s), [blur], reason: 'the base\'s colour is not on it');
      expect(namesOf(t), [blur, ...tinted]);
      expect(
        t.effects.last.values['ADBE Tint-0001']!.value,
        [0, 0, 1, 1],
        reason: 'its own colour',
      );
      expect(s.blend, LayerBlendMode.multiply);
      expect((a.enabled, s.enabled, t.enabled), (true, true, false));
      // Each shows its own picture of the cel the base's blocks show.
      for (final layer in [a, s, t]) {
        expect(layer.timeRemap, [
          (frame: 0, source: 0),
          (frame: 2, source: 2),
          (frame: 3, source: 1),
          (frame: 5, source: 2),
        ], reason: layer.name);
      }
      expect([
        for (final layer in (s.source as AeCompSource).comp.layers)
          (layer.source as AeStill).path,
      ], ['A1_S.png', 'A2_S.png']);
    });

    test('a cel none of whose rows is in a colour is one picture, as the '
        'Cels tab makes it — one switched off is none', () {
      final base = row('a', blocks: {0: ('1', 6)});
      final rows = [
        base,
        riding('s', base).copyWith(layerColor: red.copyWith(isOn: false)),
      ];
      expect(filesOf(projectWith(rows)), {
        'A1.png': [('A', null), ('S', red.copyWith(isOn: false))],
      });
      expect(
        [
          for (final layer in compNamed(compsOf(rows), 'C1 canvas').layers)
            layer.name,
        ],
        ['A'],
      );
    });

    test('is cut by the base it rides where it clips to it', () {
      final base = row('a', blocks: {0: ('1', 6)}).copyWith(layerColor: red);
      final comps = compsOf([base, riding('s', base).copyWith(
        clipsToBelow: true,
      )]);
      final canvas = compNamed(comps, 'C1 canvas');
      expect([for (final layer in canvas.layers) layer.name], ['A']);
      final clip = (canvas.layers.single.source as AeCompSource).comp;
      expect(
        [for (final layer in clip.layers) layer.name],
        ['A', 'S', 'A stencil'],
      );
      expect(namesOf(layerNamed(clip, 'S')), isEmpty);
    });

    test('⛔takes no name another file has', () {
      final base = row('a', blocks: {0: ('1', 6)}).copyWith(layerColor: red);
      final comps = filesOf(
        projectWith([
          base,
          riding('s', base).copyWith(name: 'x/y'),
          riding('t', base).copyWith(name: 'X:Y'),
          row('b', blocks: {0: ('y', 6)}).copyWith(name: 'A1_x_'),
        ]),
      );
      expect(comps.keys, [
        'A1.png',
        'A1_x_y_2.png',
        'A1_X_Y_3.png',
        'A1_x_y.png',
      ]);
    });

    test('⛔brings back no cel the hand turned off', () {
      final base = row('a', blocks: {0: ('1', 2), 2: ('2', 2)}).copyWith(
        layerColor: red,
      );
      final project = projectWith([base, riding('s', base)]).copyWith(
        exportOverrides: ExportProjectOverrides(
          celsCutDeltas: {
            const CutId('cut'): ExportCelsCutDelta(
              skippedCels: {(row: base.id, cel: const FrameId('a-1'))},
            ),
          },
        ),
      );
      expect(filesOf(project).keys, ['A2.png', 'A2_S.png']);
    });

    test('riding a base whose cels do not go out is laid as itself, in the '
        'cel\'s one file', () {
      final base = row('a', blocks: {0: ('1', 6)}).copyWith(isVisible: false);
      final project = projectWith([
        base,
        riding('s', base).copyWith(layerColor: blue),
      ]).copyWith(
        exportOverrides: ExportProjectOverrides(
          celsCutDeltas: {
            const CutId('cut'): ExportCelsCutDelta(
              layerOverrides: {base.id: false},
            ),
          },
        ),
      );
      expect(filesOf(project), {
        'A1.png': [('S', null)],
      });
      final layer = compNamed(compsIn(project), 'C1 canvas').layers.single;
      expect(layer.name, 'S');
      expect(layer.enabled, isTrue, reason: 'its own eye, not the base\'s');
      expect(namesOf(layer), tinted);
    });

    test('is laid in every cut linked to the one its cels are listed in, '
        'each cel where that cut\'s blocks show it', () {
      // C1 shows cel 1, C2 cel 2: the bank is the pair's, and each cel is
      // composited in the cut that shows it.
      List<Layer> rowsOf(String cut, String shown) {
        final base = Layer(
          id: LayerId('$cut-a'),
          name: 'A',
          mark: key,
          frames: [frame('a', '1'), frame('a', '2')],
          timeline: {
            0: TimelineExposure.drawing(FrameId('a-$shown'), length: 2),
          },
          layerColor: red,
        );
        return [
          base,
          Layer(
            id: LayerId('$cut-s'),
            name: 'S',
            mark: key,
            frames: [frame('s', '1'), frame('s', '2')],
            attachedToLayerId: base.id,
            baseFrameLinks: {
              const FrameId('a-1'): const FrameId('s-1'),
              const FrameId('a-2'): const FrameId('s-2'),
            },
          ),
        ];
      }

      final project = pairOf(rowsOf('c1', '1'), rowsOf('c2', '2'));

      expect(filesOf(project), {
        'A1.png': [('A', null)],
        'A1_S.png': [('S', null)],
        'A2.png': [('A', null)],
        'A2_S.png': [('S', null)],
      });
      final comps = compsIn(project);
      for (final (cut, source) in [('C1', 0), ('C2', 1)]) {
        final [a, s] = compNamed(comps, '$cut canvas').layers;
        expect((a.name, s.name), ('A', 'S'), reason: cut);
        for (final layer in [a, s]) {
          expect(
            layer.timeRemap.first,
            (frame: 0, source: source),
            reason: '$cut ${layer.name}',
          );
        }
        expect(namesOf(a), tinted);
        expect(namesOf(s), isEmpty);
      }
    });
  });

  // Card a-free-attachs-own-timing-is-lost-in-after-effects (검증
  // 2026-12-23): a cel's one file held what a FREE attach row shows where the
  // cel first shows, and the base's blocks alone changed it.
  group('a row that keeps a time of its own', () {
    /// A row riding [base] whose own [blocks] show its cels.
    Layer free(
      String id,
      Layer base, {
      required Map<int, (String, int)> blocks,
    }) => row(id, blocks: blocks).copyWith(
      attachedToLayerId: base.id,
      attachedMode: AttachedMode.free,
    );

    /// The path of the picture each layer of [project]'s canvas comp shows at
    /// each of its frames, null where it shows none.
    Map<String, List<String?>> shownIn(Project project, {String cut = 'C1'}) {
      final comp = compNamed(compsIn(project), '$cut canvas');
      return {
        for (final layer in comp.layers)
          layer.name: [
            for (var frame = 0; frame < comp.frames; frame += 1)
              pathAt(layer, frame),
          ],
      };
    }

    test('🎯changes over a base that holds one cel, a file for each drawing '
        'it shows', () {
      final base = row('a', blocks: {0: ('1', 6)});
      final project = projectWith([
        base,
        free('s', base, blocks: {0: ('1', 1), 1: ('2', 2), 3: ('3', 3)}),
      ]);
      expect(filesOf(project), {
        'A1.png': [('A', null)],
        'A1_S.png': [('S', null)],
        'A1_S_2.png': [('S', null)],
        'A1_S_3.png': [('S', null)],
      });
      expect(shownIn(project), {
        'A': List.filled(6, 'A1.png'),
        'S': [
          'A1_S.png',
          'A1_S_2.png',
          'A1_S_2.png',
          'A1_S_3.png',
          'A1_S_3.png',
          'A1_S_3.png',
        ],
      });
      final cels = layerNamed(compNamed(compsIn(project), 'C1 canvas'), 'S');
      expect(
        [
          for (final cel in (cels.source as AeCompSource).comp.layers) cel.name,
        ],
        ['1', '2', '3'],
        reason: 'its own cels, not the base\'s',
      );
    });

    test('shows where its own blocks do — one drawing over two cels of the '
        'base, one again later, one where the base has none — and a row '
        'synced to the base goes on with it', () {
      final base = row('a', blocks: {0: ('1', 2), 2: ('2', 2)});
      final project = projectWith([
        base,
        riding('t', base),
        free('s', base, blocks: {1: ('1', 2), 3: ('2', 1), 4: ('1', 1)}),
      ]);
      expect(
        {
          for (final cel in planOf(project).writtenCels)
            cel.fileName: celGroupFirstExposure(cel),
        },
        {
          'A1.png': 0,
          'A2.png': 2,
          'A1_T.png': 0,
          'A2_T.png': 2,
          'A1_S.png': 1,
          'A2_S.png': 3,
        },
        reason: 'each made as where it first shows',
      );
      expect(shownIn(project), {
        'A': ['A1.png', 'A1.png', 'A2.png', 'A2.png', null, null],
        'T': ['A1_T.png', 'A1_T.png', 'A2_T.png', 'A2_T.png', null, null],
        'S': [null, 'A1_S.png', 'A1_S.png', 'A2_S.png', 'A1_S.png', null],
      });
    });

    test('writes a drawing no cel of the base is up with, and one with no '
        'name', () {
      final base = row('a', blocks: {2: ('1', 2)});
      final own = free('s', base, blocks: {0: ('1', 2), 4: ('2', 2)});
      final project = projectWith([
        base,
        own.copyWith(
          frames: [
            for (final cel in own.frames)
              if (cel.name == '2') Frame(id: cel.id, duration: 1) else cel,
          ],
        ),
      ]);
      expect(shownIn(project), {
        'A': [null, null, 'A1.png', 'A1.png', null, null],
        'S': ['A1_S.png', 'A1_S.png', null, null, 'A1_S_2.png', 'A1_S_2.png'],
      });
    });

    test('⛔is not there while a cel the hand turned off is up, nor a drawing '
        'seen with it alone', () {
      final base = row('a', blocks: {0: ('1', 1), 1: ('2', 3), 4: ('3', 2)});
      final project = projectWith([
        base,
        free(
          's',
          base,
          blocks: {1: ('1', 1), 2: ('alone', 1), 3: ('2', 2), 5: ('1', 1)},
        ),
      ]).copyWith(
        exportOverrides: ExportProjectOverrides(
          celsCutDeltas: {
            const CutId('cut'): ExportCelsCutDelta(
              skippedCels: {(row: base.id, cel: const FrameId('a-2'))},
            ),
          },
        ),
      );
      expect(shownIn(project), {
        'A': ['A1.png', null, null, null, 'A3.png', 'A3.png'],
        'S': [null, null, null, null, 'A3_S.png', 'A3_S_2.png'],
      });
      expect(filesOf(project).keys, [
        'A1.png',
        'A3.png',
        'A3_S.png',
        'A3_S_2.png',
      ]);
    });

    test('⛔writes nothing of a stack none of whose cels go out', () {
      final base = row('a', blocks: {0: ('1', 6)});
      final project = projectWith([
        base,
        free('s', base, blocks: {0: ('1', 3), 3: ('2', 3)}),
      ]).copyWith(
        exportOverrides: ExportProjectOverrides(
          celsCutDeltas: {
            const CutId('cut'): ExportCelsCutDelta(offRows: {base.id}),
          },
        ),
      );
      expect(filesOf(project), isEmpty);
    });

    test('is the base, and what is synced to it, where the hand has a row '
        'riding it number the cels', () {
      final base = row('a', blocks: {0: ('1', 1), 1: ('2', 5)});
      final own = free('s', base, blocks: {0: ('1', 6)});
      final project = projectWith([base, riding('t', base), own]).copyWith(
        exportOverrides: ExportProjectOverrides(
          celsCutDeltas: {
            const CutId('cut'): ExportCelsCutDelta(
              axisPicks: {base.id: own.id},
            ),
          },
        ),
      );
      expect(shownIn(project), {
        'A': ['A1_A.png', ...List.filled(5, 'A1_A_2.png')],
        'T': ['A1_T.png', ...List.filled(5, 'A1_T_2.png')],
        'S': List.filled(6, 'A1.png'),
      });
    });

    test('is every row of a stack but the one that numbers it, its base not '
        'going out', () {
      final base = row('a', blocks: {0: ('1', 6)});
      final project = projectWith([
        base,
        free('s', base, blocks: {0: ('1', 2), 2: ('2', 4)}),
        free('t', base, blocks: {0: ('1', 6)}),
      ]).copyWith(
        exportOverrides: ExportProjectOverrides(
          celsCutDeltas: {
            const CutId('cut'): ExportCelsCutDelta(
              layerOverrides: {base.id: false},
            ),
          },
        ),
      );
      expect(shownIn(project), {
        'S': [
          'A1_S.png',
          'A1_S.png',
          ...List.filled(4, 'A1_S_2.png'),
        ],
        'T': List.filled(6, 'A1.png'),
      });
    });

    test('has each cut linked to the one listed show what it does there, a '
        'drawing the pair shows once a file', () {
      List<Layer> rowsOf(String cut, Map<int, String> shows) {
        final base = Layer(
          id: LayerId('$cut-a'),
          name: 'A',
          mark: key,
          frames: [frame('a', '1')],
          timeline: {
            0: const TimelineExposure.drawing(FrameId('a-1'), length: 2),
          },
        );
        return [
          base,
          Layer(
            id: LayerId('$cut-s'),
            name: 'S',
            mark: key,
            frames: [
              for (final name in ['1', '2', '3']) frame('s', name),
            ],
            timeline: {
              for (final MapEntry(key: at, value: name) in shows.entries)
                at: TimelineExposure.drawing(FrameId('s-$name'), length: 1),
            },
            attachedToLayerId: base.id,
            attachedMode: AttachedMode.free,
          ),
        ];
      }

      final project = pairOf(
        rowsOf('c1', {0: '1', 1: '2'}),
        rowsOf('c2', {0: '2', 1: '3'}),
      );
      expect(filesOf(project).keys, [
        'A1.png',
        'A1_S.png',
        'A1_S_2.png',
        'A1_S_3.png',
      ]);
      expect(shownIn(project)['S'], ['A1_S.png', 'A1_S_2.png']);
      expect(shownIn(project, cut: 'C2')['S'], ['A1_S_2.png', 'A1_S_3.png']);
    });
  });

  test('🎯a row\'s layer is laid at its animated opacity alone, its static '
      'one in its cels\' pictures already — a folder\'s on its comp', () {
    final fade = TransformTrack.empty().copyWith(
      opacity: PropertyTrack<double>.empty().withKey(0, 1).withKey(4, 0.5),
    );
    AeChannel strengthOf(Layer layer) =>
        layerNamed(
          compNamed(compsOf([layer]), 'C1 canvas'),
          'A',
        ).transform!.opacity;
    final half = row('a', blocks: {0: ('1', 6)}).copyWith(opacity: 0.5);

    expect(strengthOf(half).value, [100], reason: '50% is in the picture');

    final fading = half.copyWith(transformTrack: fade);
    final frames = strengthOf(fading).frames!;
    expect(frames[0], [100]);
    expect(frames[4], [50]);

    final comps = compsOf([
      fading.copyWith(folderId: const LayerId('f')),
      folder('f').copyWith(opacity: 0.25),
    ]);
    final f = layerNamed(compNamed(comps, 'C1 canvas'), 'F');
    expect(f.transform!.opacity.value, [25], reason: 'no picture holds it');
    expect(
      layerNamed((f.source as AeCompSource).comp, 'A')
          .transform!
          .opacity
          .frames![4],
      [50],
    );

    expect(
      strengthOf(fading.copyWith(transformEnabled: false)).value,
      [100],
      reason: 'its transform switched off',
    );
  });

  // Card a-lent-folder-is-empty-in-after-effects (관제 2026-12-20): a folder
  // that lends its shape has its eye off, and its comp was laid with every
  // layer of it off.
  test('the comp of a folder switched off holds its rows as their own eyes '
      'say — a row, a folder and an adjustment row alike', () {
    Layer shade(String id) => Layer(
      id: LayerId(id),
      name: id.toUpperCase(),
      kind: LayerKind.adjustment,
      frames: const [],
      folderId: const LayerId('f'),
      effects: [blurOf(20)],
    );
    final comps = compsOf([
      row('a', blocks: {0: ('1', 6)}).copyWith(
        matte: const TrackMatte(row: LayerId('f')),
      ),
      row('on', blocks: {0: ('1', 6)}, folder: 'f'),
      row('off', blocks: {0: ('1', 6)}, folder: 'f').copyWith(isVisible: false),
      row('in', blocks: {0: ('1', 6)}, folder: 'own'),
      folder('own', blend: LayerBlendMode.multiply).copyWith(
        folderId: const LayerId('f'),
      ),
      row('thru', blocks: {0: ('1', 6)}, folder: 'shut'),
      folder('shut').copyWith(
        folderId: const LayerId('f'),
        isVisible: false,
      ),
      shade('lit'),
      shade('dark').copyWith(isVisible: false),
      folder('f').copyWith(isVisible: false),
    ]);
    final canvasComp = compNamed(comps, 'C1 canvas');
    final lent = layerNamed(canvasComp, 'F');
    expect(lent.enabled, isFalse, reason: 'the folder\'s own eye');
    final inside = (lent.source as AeCompSource).comp;
    expect(
      {
        for (final layer in inside.layers)
          if (layer.source is! AeNullSource) layer.name: layer.enabled,
      },
      {
        'ON': true,
        'OFF': false,
        'OWN': true,
        'THRU': false,
        'LIT': true,
        'DARK': false,
      },
    );
    final own = (layerNamed(inside, 'OWN').source as AeCompSource).comp;
    expect(layerNamed(own, 'IN').enabled, isTrue);
  });

  test('an adjustment row is an adjustment layer over the rows under it, '
      'its strength the mix — none where AE has none of its effects', () {
    final comps = compsOf([
      row('a', blocks: {0: ('1', 6)}),
      Layer(
        id: const LayerId('g'),
        name: 'G',
        kind: LayerKind.adjustment,
        frames: const [],
        opacity: 0.25,
        effects: [blurOf(20)],
      ),
      Layer(
        id: const LayerId('n'),
        name: 'N',
        kind: LayerKind.adjustment,
        frames: const [],
        effects: [
          LayerEffect(id: const EffectId('n'), kind: EffectKind.celNumber),
        ],
      ),
    ]);
    final canvasComp = compNamed(comps, 'C1 canvas');
    expect(canvasComp.layers.map((layer) => layer.name), ['A', 'G']);
    final grade = layerNamed(canvasComp, 'G');
    expect(grade.source, isA<AeAdjustmentSource>());
    expect(grade.transform!.opacity.value, [25]);
    expect(grade.effects.single.matchName, 'ADBE Box Blur2');
    expect(canvasComp.leftOut, [
      (row: 'N', what: AeLeftOut.effect),
    ], reason: 'laid nowhere, said');
  });

  test('a folder that is a picture of its own wears its effects on its '
      'comp\'s layer', () {
    final comps = compsOf([
      folder('f').copyWith(effects: [blurOf(10)]),
      row('a', blocks: {0: ('1', 6)}, folder: 'f'),
    ]);
    final f = layerNamed(compNamed(comps, 'C1 canvas'), 'F');
    expect(f.source, isA<AeCompSource>());
    expect(f.effects.single.matchName, 'ADBE Box Blur2');
  });

  // 🗣️I-117-Q2: an effect AE has no kin of is not carried (Q2) — and is
  // said, by the row that wears it, as a PSD's rows say theirs; one
  // switched off draws nothing in the app either.
  test('a row wearing an effect AE has no kin of is said, once; one '
      'switched off is not', () {
    LayerEffect number({bool enabled = true}) => LayerEffect(
      id: const EffectId('n'),
      kind: EffectKind.celNumber,
      enabled: enabled,
    );
    final comps = compsOf([
      row(
        'a',
        blocks: {0: ('1', 6)},
      ).copyWith(effects: [number(), number(), blurOf(10)]),
      row('b', blocks: {0: ('1', 6)}).copyWith(
        effects: [number(enabled: false)],
      ),
      folder('f').copyWith(effects: [number()]),
      row('c', blocks: {0: ('1', 6)}, folder: 'f'),
    ]);
    final canvas = compNamed(comps, 'C1 canvas');
    expect(canvas.leftOut, [
      (row: 'A', what: AeLeftOut.effect),
      (row: 'F', what: AeLeftOut.effect),
    ]);
    expect(
      layerNamed(canvas, 'A').effects.map((effect) => effect.matchName),
      ['ADBE Box Blur2'],
    );
  });

  // fx-masks-and-mattes: a mask is its layer's own in AE — carried, not said
  // as an effect AE has none of; one not drawn yet cuts nothing, and is
  // nothing there either.
  test('a row\'s masks, a folder\'s and an adjustment row\'s are their '
      'layers\' own', () {
    LayerEffect mask({MaskShape? drawn}) => LayerEffect(
      id: const EffectId('m'),
      kind: EffectKind.mask,
      drawn: drawn,
    );
    final masks = [
      mask(drawn: MaskShape.rect),
      mask(),
      mask(drawn: MaskShape.ellipse),
    ];
    final comps = compsOf([
      row('a', blocks: {0: ('1', 6)}).copyWith(
        effects: [...masks, blurOf(10)],
      ),
      folder('f').copyWith(effects: masks),
      row('c', blocks: {0: ('1', 6)}, folder: 'f'),
      Layer(
        id: const LayerId('v'),
        name: 'V',
        kind: LayerKind.adjustment,
        frames: const [],
        effects: [...masks, blurOf(10)],
      ),
    ]);
    final canvas = compNamed(comps, 'C1 canvas');
    for (final name in ['A', 'F', 'V']) {
      expect(layerNamed(canvas, name).masks, hasLength(2), reason: name);
    }
    expect(canvas.leftOut, isEmpty);
  });

  // Card a-clip-goes-to-after-effects-as-preserve-transparency: a clip to
  // the layer below (I-92) is handed to After Effects as a comp of the
  // group — the one picture the app paints it as, laid as the app lays it
  // (관제 2026-12-22, measured beside the app).
  group('a clipping group', () {
    AeComp groupOf(AeLayer layer) => (layer.source as AeCompSource).comp;

    test('🎯is the base in its whole colour, the rows clipped to it over it '
        'in their blends, and the base cutting it all — laid where the '
        'base stood, at its blend and animated strength', () {
      final fade = TransformTrack.empty().copyWith(
        opacity: PropertyTrack<double>.empty().withKey(0, 1).withKey(4, 0.5),
      );
      final canvas = compNamed(
        compsOf([
          row('a', blocks: {0: ('1', 6)}).copyWith(clipsToBelow: true),
          row(
            'b',
            blocks: {0: ('1', 6)},
            blend: LayerBlendMode.multiply,
            transformTrack: fade,
          ),
          row(
            'c',
            blocks: {0: ('1', 6)},
            blend: LayerBlendMode.screen,
          ).copyWith(clipsToBelow: true),
          row('d', blocks: {0: ('1', 6)}).copyWith(clipsToBelow: true),
          row('e', blocks: {0: ('1', 6)}),
        ]),
        'C1 canvas',
      );
      expect(
        [for (final layer in canvas.layers) layer.name],
        ['B', 'E'],
        reason: 'A clips to nothing: the app paints it nowhere',
      );
      expect(canvas.leftOut, isEmpty);
      final laid = layerNamed(canvas, 'B');
      expect(laid.blend, LayerBlendMode.multiply);
      expect(laid.transform!.opacity.frames![4], [50]);
      final clip = groupOf(laid);
      expect((clip.name, clip.tucked), ('B clipping', true));
      expect(
        [
          for (final layer in clip.layers)
            (
              layer.name,
              whole: layer.effects.contains(aeWholeAlpha),
              layer.blend,
              stencils: layer.stencils,
            ),
        ],
        const [
          ('B', whole: true, LayerBlendMode.normal, stencils: false),
          ('C', whole: false, LayerBlendMode.screen, stencils: false),
          ('D', whole: false, LayerBlendMode.normal, stencils: false),
          ('B stencil', whole: false, LayerBlendMode.normal, stencils: true),
        ],
      );
      expect(
        groupOf(
          layerNamed(clip, 'B'),
        ).layers.single.transform!.opacity.value,
        [100],
        reason: 'its strength is the group\'s, once',
      );
    });

    test('🎯lays its base twice as one comp, posed and in its chain there, '
        'each unmoved over it — made whole as it lies, as the app makes it',
        () {
      final moved = TransformTrack.empty().copyWith(
        position: PropertyTrack<CanvasPoint>.empty().withKey(
          0,
          CanvasPoint(x: 2.5, y: 4),
        ),
      );
      final canvas = compNamed(
        compsOf([
          row(
            'b',
            blocks: {0: ('1', 6)},
            blend: LayerBlendMode.multiply,
            transformTrack: moved,
          ),
          row('c', blocks: {0: ('1', 6)}).copyWith(clipsToBelow: true),
        ]),
        'C1 canvas',
      );
      final clip = groupOf(layerNamed(canvas, 'B'));
      final whole = layerNamed(clip, 'B');
      final cutting = layerNamed(clip, 'B stencil');
      expect(aeWholeAlpha.matchName, 'ADBE Shift Channels');
      expect(
        {
          for (final MapEntry(:key, :value) in aeWholeAlpha.values.entries)
            key: value.value,
        },
        {'ADBE Shift Channels-0001': [9]},
        reason: 'Take Alpha From: Full On',
      );
      final base = groupOf(whole);
      expect((base.name, base.tucked), ('B base', true));
      expect(groupOf(cutting), same(base));
      for (final layer in [whole, cutting, layerNamed(canvas, 'B')]) {
        expect(layer.transform!.anchor.value, [4, 4]);
        expect(layer.transform!.position.value, [4, 4]);
      }
      final posed = base.layers.single;
      expect(posed.transform!.position.value, [2.5, 4]);
      expect(posed.transform!.opacity.value, [100]);
      expect(posed.blend, LayerBlendMode.normal);
      expect(groupOf(posed).name, 'B cels');
    });

    test('wears the base\'s eye, a clipped row its own; a folder clips and '
        'is clipped to as a row, and the folder passing them through is a '
        'null in the group\'s comp', () {
      final comps = compsOf([
        row('b', blocks: {0: ('1', 6)}, folder: 'p').copyWith(
          isVisible: false,
        ),
        row('x', blocks: {0: ('1', 6)}, folder: 'g'),
        folder('g').copyWith(
          folderId: const LayerId('p'),
          clipsToBelow: true,
        ),
        row('c', blocks: {0: ('1', 6)}, folder: 'p').copyWith(
          clipsToBelow: true,
          isVisible: false,
        ),
        folder('p'),
      ]);
      final canvas = compNamed(comps, 'C1 canvas');
      expect([for (final layer in canvas.layers) layer.name], ['B']);
      final laid = layerNamed(canvas, 'B');
      expect((laid.enabled, laid.parent), (false, null));
      final clip = groupOf(laid);
      expect(
        [for (final layer in clip.layers) layer.name],
        ['P', 'B', 'G', 'C', 'B stencil'],
      );
      final base = groupOf(layerNamed(clip, 'B'));
      expect([for (final layer in base.layers) layer.name], ['P', 'B']);
      for (final (comp, name, enabled) in [
        (base, 'B', true),
        (clip, 'G', true),
        (clip, 'C', false),
      ]) {
        final p = layerNamed(comp, 'P');
        expect(p.source, isA<AeNullSource>());
        final layer = layerNamed(comp, name);
        expect(layer.parent, same(p), reason: name);
        expect(layer.enabled, enabled, reason: name);
      }
      expect(layerNamed(clip, 'B').enabled, isTrue);
      expect(layerNamed(clip, 'B stencil').enabled, isTrue);
      expect(groupOf(layerNamed(clip, 'G')).name, 'G');
    });

    test('lays a clipped row\'s matte in its comp — the row again, its eye '
        'off, where it is not of the group — and the base\'s on itself', () {
      final canvas = compNamed(
        compsOf([
          row('m', blocks: {0: ('1', 6)}).copyWith(isVisible: false),
          row('b', blocks: {0: ('1', 6)}).copyWith(
            matte: const TrackMatte(row: LayerId('m'), inverted: true),
          ),
          row('c', blocks: {0: ('1', 6)}).copyWith(
            clipsToBelow: true,
            matte: const TrackMatte(row: LayerId('m'), byLuminance: true),
          ),
        ]),
        'C1 canvas',
      );
      final laid = layerNamed(canvas, 'B');
      final (:layer, :by, :luminance, :inverted) = canvas.mattes.single;
      expect(layer, same(laid));
      expect(by, same(layerNamed(canvas, 'M')));
      expect((luminance, inverted), (false, true));
      final clip = groupOf(laid);
      expect(
        [for (final layer in clip.layers) layer.name],
        ['B', 'M', 'C', 'B stencil'],
      );
      final again = layerNamed(clip, 'M');
      expect(again.enabled, isFalse);
      // Seen where it stands as well, it is not seen a second time here.
      final shown = compNamed(
        compsOf([
          row('m', blocks: {0: ('1', 6)}),
          row('b', blocks: {0: ('1', 6)}),
          row('c', blocks: {0: ('1', 6)}).copyWith(
            clipsToBelow: true,
            matte: const TrackMatte(row: LayerId('m')),
          ),
        ]),
        'C1 canvas',
      );
      expect(layerNamed(shown, 'M').enabled, isTrue);
      expect(
        layerNamed(groupOf(layerNamed(shown, 'B')), 'M').enabled,
        isFalse,
      );
      final inside = clip.mattes.single;
      expect(inside.layer, same(layerNamed(clip, 'C')));
      expect(inside.by, same(again));
      expect((inside.luminance, inside.inverted), (true, false));
      expect(canvas.leftOut, isEmpty);
    });

    test('⛔shows a clipped row through its base as it is drawn, not as it '
        'is made whole', () {
      final clip = groupOf(
        layerNamed(
          compNamed(
            compsOf([
              row('b', blocks: {0: ('1', 6)}),
              row('c', blocks: {0: ('1', 6)}).copyWith(
                clipsToBelow: true,
                matte: const TrackMatte(row: LayerId('b')),
              ),
            ]),
            'C1 canvas',
          ),
          'B',
        ),
      );
      expect(
        [for (final layer in clip.layers) layer.name],
        ['B', 'C', 'B stencil'],
        reason: 'the base cuts from the top, lent or not',
      );
      expect(clip.mattes.single.by, same(layerNamed(clip, 'B stencil')));
    });

    test('⛔has no row clipped to a row the comp lays nothing of: that one '
        'is laid whole, and said', () {
      final canvas = compNamed(
        compsOf([
          row('b', blocks: const {}),
          row('c', blocks: {0: ('1', 6)}).copyWith(clipsToBelow: true),
        ]),
        'C1 canvas',
      );
      expect([for (final layer in canvas.layers) layer.name], ['C']);
      expect(canvas.leftOut, [(row: 'C', what: AeLeftOut.clipping)]);
    });
  });

  // 🗣️fx-masks-and-mattes-Q1 (유저 2026-12): a track matte is After Effects'
  // own, so it is handed on as one — layer by layer of the comp the two are
  // laid in.
  test('a row shown through another of its comp is so there, however it is '
      'read — the one it names laid with its eye off', () {
    for (final (byLuminance, inverted) in const [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ]) {
      final canvas = compNamed(
        compsOf([
          row('a', blocks: {0: ('1', 6)}).copyWith(
            matte: TrackMatte(
              row: const LayerId('m'),
              byLuminance: byLuminance,
              inverted: inverted,
            ),
          ),
          row('m', blocks: {0: ('1', 6)}).copyWith(isVisible: false),
        ]),
        'C1 canvas',
      );
      final (:layer, :by, :luminance, inverted: turned) =
          canvas.mattes.single;
      expect(layer, same(layerNamed(canvas, 'A')));
      expect(by, same(layerNamed(canvas, 'M')));
      expect((luminance, turned), (byLuminance, inverted));
      expect(canvas.leftOut, isEmpty);
    }
  });

  test('a folder shown through a row, or lending one its shape, is one layer '
      'of the comp — a row in another comp than its matte is said', () {
    final lent = compNamed(
      compsOf([
        row('a', blocks: {0: ('1', 6)}).copyWith(
          matte: const TrackMatte(row: LayerId('f')),
        ),
        row('x', blocks: {0: ('1', 6)}, folder: 'f'),
        folder('f').copyWith(isVisible: false),
      ]),
      'C1 canvas',
    );
    expect(lent.mattes.single.by, same(layerNamed(lent, 'F')));

    // Its own eye open, in a folder whose eye is off: seen as a matte alone
    // all the same.
    final inside = compNamed(
      compsOf([
        row('a', blocks: {0: ('1', 6)}).copyWith(
          matte: const TrackMatte(row: LayerId('f')),
        ),
        row('x', blocks: {0: ('1', 6)}, folder: 'f'),
        folder('f').copyWith(folderId: const LayerId('g')),
        folder('g').copyWith(isVisible: false),
      ]),
      'C1 canvas',
    );
    expect(inside.mattes.single.by, same(layerNamed(inside, 'F')));

    final apart = compsOf([
      row('a', blocks: {0: ('1', 6)}).copyWith(
        matte: const TrackMatte(row: LayerId('x')),
      ),
      row('x', blocks: {0: ('1', 6)}, folder: 'f'),
      folder('f', blend: LayerBlendMode.multiply),
    ]);
    final canvas = compNamed(apart, 'C1 canvas');
    expect(canvas.mattes, isEmpty);
    expect(canvas.leftOut, [(row: 'A', what: AeLeftOut.matte)]);
    expect(
      aeLeftOutOf([canvas]),
      [trackMatteNotApplied('A')],
    );
  });

  test('a folder that passes a blend or an adjustment through at less than '
      'its whole strength is said: its comp keeps them in', () {
    List<ImportWarning> saidOf(List<Layer> held, Layer folder) => aeLeftOutOf([
      compNamed(
        compsOf([
          row('a', blocks: {0: ('1', 6)}),
          ...held,
          folder,
        ]),
        'C1 canvas',
      ),
    ]);
    final plain = row('x', blocks: {0: ('1', 6)}, folder: 'f');
    final blending = plain.copyWith(blendMode: LayerBlendMode.multiply);
    final filter = createAdjustmentLayer(id: const LayerId('fx'), name: 'FX')
        .copyWith(
          folderId: const LayerId('f'),
          effects: [
            LayerEffect.defaults(
              id: const EffectId('blur'),
              kind: EffectKind.blur,
            ).withParameter('blurriness', EffectParameter(value: 7)),
          ],
        );
    final half = folder('f').copyWith(opacity: 0.5);

    expect(saidOf([blending], half), [passThroughNotApplied('F')]);
    expect(saidOf([plain, filter], half), [passThroughNotApplied('F')]);
    // ⛔Nothing of one that keeps nothing in: whole, of rows in normal —
    // whatever lies outside it —, with what blends in it hidden, hidden
    // itself, or one picture in the app too.
    expect(saidOf([blending], folder('f')), isEmpty);
    expect(saidOf([plain], half), isEmpty);
    expect(
      saidOf([
        row('b', blocks: {0: ('1', 6)})
            .copyWith(blendMode: LayerBlendMode.multiply),
        plain,
      ], half),
      isEmpty,
    );
    expect(
      saidOf([plain, blending.copyWith(isVisible: false)], half),
      isEmpty,
    );
    expect(saidOf([blending], half.copyWith(isVisible: false)), isEmpty);
    expect(
      saidOf([blending], half.copyWith(blendMode: LayerBlendMode.normal)),
      isEmpty,
    );
  });

  group('a row an effect reads', () {
    LayerEffect reading(
      String row, {
      EffectKind kind = EffectKind.displacementMap,
      String parameter = 'displacementLayer',
      bool enabled = true,
    }) => LayerEffect(
      id: EffectId('reads $row'),
      kind: kind,
      enabled: enabled,
    ).withLayer(parameter, LayerId(row));

    AeComp mapIn(AeComp comp, String row) =>
        (comp.maps[LayerId(row)]!.source as AeCompSource).comp;

    // After Effects reads a layer as it was before its effects and its
    // transform; the app as it shows (🗣️I-132-Q21 a), its eye not asked and
    // in no blend.
    test('🎯is read as it shows by itself: a comp of it alone, on a layer '
        'switched off', () {
      final comps = compsOf([
        folder('f'),
        row('m', blocks: {0: ('1', 6)}, folder: 'f').copyWith(
          isVisible: false,
          blendMode: LayerBlendMode.multiply,
          effects: [blurOf(10)],
        ),
        row('a', blocks: {0: ('1', 6)}).copyWith(effects: [reading('m')]),
        row('b', blocks: {0: ('1', 6)}).copyWith(
          effects: [
            reading('m', kind: EffectKind.setMatte, parameter: 'takenMatte'),
          ],
        ),
      ]);
      final canvas = compNamed(comps, 'C1 canvas');
      expect(
        [for (final layer in canvas.layers) layer.name],
        ['F', 'M map', 'M', 'A', 'B'],
      );
      expect(canvas.maps, {
        const LayerId('m'): same(layerNamed(canvas, 'M map')),
      });
      final read = layerNamed(canvas, 'M map');
      expect(read.enabled, isFalse);
      expect(read.transform!.position.value, [
        canvas.width / 2,
        canvas.height / 2,
      ]);
      final alone = mapIn(canvas, 'm');
      expect([for (final layer in alone.layers) layer.name], ['F', 'M']);
      final shown = layerNamed(alone, 'M');
      expect((shown.enabled, shown.blend), (true, LayerBlendMode.normal));
      expect(shown.effects.single.matchName, 'ADBE Box Blur2');
      expect(shown.parent, same(layerNamed(alone, 'F')));
      expect(comps.where((comp) => comp.name == 'M map'), hasLength(1));
      expect(comps.indexOf(alone), lessThan(comps.indexOf(canvas)));
      expect(
        layerNamed(canvas, 'A').effects.single.reads,
        const LayerId('m'),
      );
      expect(canvas.leftOut, isEmpty);
    });

    test('is in each comp its readers are laid in: a folder\'s, a clipping '
        'group\'s and its base\'s', () {
      final clip = compsOf([
        row('m', blocks: {0: ('1', 6)}),
        row('b', blocks: {0: ('1', 6)}).copyWith(effects: [reading('m')]),
        row('c', blocks: {0: ('1', 6)}).copyWith(
          clipsToBelow: true,
          effects: [reading('m')],
        ),
      ]);
      expect(compNamed(clip, 'C1 canvas').maps, isEmpty);
      for (final name in ['B clipping', 'B base']) {
        final comp = compNamed(clip, name);
        expect(comp.maps.keys, [const LayerId('m')], reason: name);
        expect(comp.layers, contains(same(comp.maps.values.single)));
      }
      expect(
        clip.where((comp) => comp.name == 'M map'),
        hasLength(1),
        reason: 'one comp of it, however many read it',
      );
      final inside = compNamed(
        compsOf([
          folder('f', blend: LayerBlendMode.multiply),
          row('m', blocks: {0: ('1', 6)}, folder: 'f'),
          row('a', blocks: {0: ('1', 6)}, folder: 'f').copyWith(
            effects: [reading('m')],
          ),
        ]),
        'F',
      );
      expect(inside.maps.keys, [const LayerId('m')]);
    });

    test('is a folder\'s comp, or read by a folder or an adjustment row, as '
        'any', () {
      final canvas = compNamed(
        compsOf([
          folder('f', blend: LayerBlendMode.multiply),
          row('m', blocks: {0: ('1', 6)}, folder: 'f'),
          folder('g').copyWith(effects: [reading('f')]),
          row('a', blocks: {0: ('1', 6)}, folder: 'g'),
          Layer(
            id: const LayerId('n'),
            name: 'N',
            kind: LayerKind.adjustment,
            frames: const [],
            effects: [reading('a')],
          ),
        ]),
        'C1 canvas',
      );
      expect(canvas.maps.keys, [const LayerId('f')]);
      expect(layerNamed(mapIn(canvas, 'f'), 'F').source, isA<AeCompSource>());
      expect(
        canvas.leftOut,
        [(row: 'N', what: AeLeftOut.effect)],
        reason: 'A is in G\'s comp',
      );
    });

    test('is no guide in its comp where it is a direction row: After Effects '
        'draws no guide of a comp laid in another', () {
      final canvas = compNamed(
        compsOf([
          row('d', blocks: {0: ('1', 6)}).copyWith(
            kind: LayerKind.instruction,
          ),
          row('a', blocks: {0: ('1', 6)}).copyWith(effects: [reading('d')]),
        ]),
        'C1 canvas',
      );
      expect(layerNamed(canvas, 'D').guide, isTrue, reason: '⛔premise');
      expect(layerNamed(mapIn(canvas, 'd'), 'D').guide, isFalse);
    });

    test('is none where the effect is off, or it is no row of the cut', () {
      final canvas = compNamed(
        compsOf([
          row('m', blocks: {0: ('1', 6)}),
          row('a', blocks: {0: ('1', 6)}).copyWith(
            effects: [reading('m', enabled: false), reading('gone')],
          ),
        ]),
        'C1 canvas',
      );
      expect(canvas.maps, isEmpty);
      expect(canvas.leftOut, isEmpty);
    });
  });

  // 🗣️I-117-Q2: what an export left out is said when it ends — the rows
  // whose effects or clip AE is not handed, and an AE layer whose blur went
  // as the nearest After Effects has (🗣️I-226-Q4 A) — once a layer however
  // many comps lay it.
  test('what AE left out or took as the nearest it has is said, once a '
      'layer', () {
    AeLayer layer(String name, Set<AeNearer> nearer) => AeLayer(
      name: name,
      source: const AeNullSource(),
      effects: [
        AeEffect(matchName: 'ADBE Box Blur2', values: {}, nearer: nearer),
      ],
    );
    AeComp comp(List<AeLayer> layers) => AeComp(
      name: 'C',
      width: 8,
      height: 8,
      frames: 1,
      layers: layers,
      leftOut: const [
        (row: 'E', what: AeLeftOut.effect),
        (row: 'G', what: AeLeftOut.clipping),
      ],
    );
    const still = AeChannel.still([0]);
    const masked = AeLayer(
      name: 'M',
      source: AeNullSource(),
      masks: [
        AeMask(
          mode: MaskMode.add,
          inverted: false,
          path: still,
          feather: still,
          opacity: still,
          expansion: still,
          nearer: {AeNearer.maskHeldAsItOpens},
        ),
      ],
    );
    final mirrored = layer('A', {AeNearer.edgeAsRepeated});
    expect(
      aeLeftOutOf([
        comp([
          mirrored,
          layer('B', {}),
          layer('C', {AeNearer.edgeAsBlack}),
          layer('V', {AeNearer.ellipseAsCircle}),
          layer('S', {AeNearer.stripAsThreeColours}),
          layer('L', {AeNearer.lensAsHardAndWhite}),
          masked,
        ]),
        comp([mirrored]),
      ]),
      [
        layerEffectsNotApplied('E'),
        clippingNotApplied('G'),
        borderTypeAsRepeatEdgePixels('A'),
        borderTypeAsBlack('C'),
        vignetteAsCircle('V'),
        gradientMapAsTritone('S'),
        lensBlurAsHardAndWhite('L'),
        maskModeAsItOpens('M'),
      ],
    );
  });
}
