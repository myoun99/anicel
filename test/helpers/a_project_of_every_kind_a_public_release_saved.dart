import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/block_marker.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/cut_sync.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/models/drawn_value.dart';
import 'package:anicel/src/models/export_overrides.dart';
import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/fx_plugin_description.dart';
import 'package:anicel/src/models/label_words.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/layer_section_defaults.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/media_reference.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_timeline.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/ruler_marker.dart';
import 'package:anicel/src/models/se_name_tag.dart';
import 'package:anicel/src/models/se_sound.dart';
import 'package:anicel/src/models/text_cel_style.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_id.dart';
import 'package:anicel/src/models/timeline_run_behavior.dart';
import 'package:anicel/src/models/timesheet_ink_keys.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte.dart';
import 'package:anicel/src/models/track_conte_laying.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_matte.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart'
    show parseAnicelZipLayoutFile;
import 'package:crypto/crypto.dart';

import 'a_file_a_public_release_saved.dart';
import 'cel_text_fixture.dart';
import 'the_presets_a_public_release_saved.dart' show effectFactsOf;

/// The project a public release leaves beside [writePublicSample]'s: one of
/// every kind of thing that hangs on another — a row in a folder, on its
/// base, cut by a matte, a sound on its line, a conte and its handwriting,
/// a cut kept in two — which a reader can lose with every cut, row and
/// picture still there (card a-1-0-1-project-opens-whole-in-the-new-code).
///
/// ⚠️BUILT BY CONSTRUCTORS, NOT OUT OF JSON: the next release writes its
/// own sample with this code, in its own format's words.
Future<File> writePublicSampleOfEveryKind(String folder) async {
  final sound = File('$folder/.sound-of-the-sample.wav')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(_soundBytes);
  try {
    final project = projectWithItsContesLaid(
      _project(),
      settledCut: (_) => null,
    );
    final cels = _cels(project);
    return await writePublicSampleOf(
      folder,
      project: project,
      cels: cels,
      media: {
        (poolPath: _soundPath, token: _soundCarry): MediaFileBytes(sound.path),
      },
      facts: {
        ...everyKindFactsOf(project, cels),
        'media': {_soundPath: _hashOf(_soundBytes)},
      },
    );
  } finally {
    sound.deleteSync();
  }
}

/// The facts of the sample at [path], read the way the app opens one.
Future<Map<String, Object?>> everyKindFactsOfFile(String path) async {
  final opened = await const AnicelFileService().open(filePath: path);
  final layout = parseAnicelZipLayoutFile(path);
  return {
    ...everyKindFactsOf(opened.project, celsShownIn(opened)),
    'media': {
      for (final MapEntry(key: pool, value: name)
          in opened.mediaEntryNames.entries)
        pool: _hashOf(
          mediaSourceDecodingFrames(
            MediaArchiveBytes.ofEntry(
              archivePath: path,
              entry: layout.entryNamed(name)!,
            ),
          ).readSync(),
        ),
    },
  };
}

/// [factsOf], and what hangs on what: said of the model as this build reads
/// it, by what a person set — never the document's own words, which a later
/// format writes anew.
///
/// ⚠️A thing is held where it is set, and left out where it stands at its
/// default: a field a later build adds is no fact of an older file.
Map<String, Object?> everyKindFactsOf(
  Project project,
  Map<BrushFrameKey, BitmapSurface> cels,
) => {
  ...factsOf(project, cels),
  'timelines': [
    for (final timeline in project.timelines)
      {
        'name': timeline.name,
        'trailing': timeline.trailingFrames,
        'markers': [
          for (final marker in timeline.rulerMarkers.inOrder)
            [marker.start, marker.length, marker.text, marker.color.name],
        ],
        'tracks': [for (final track in timeline.tracks) _trackFacts(track)],
      },
  ],
  'links': {
    'rows': [
      for (final group in project.linkRegistry.groups)
        [
          for (final member in group.members)
            '${member.cutId.value}/${member.layerId.value}',
        ],
    ],
    'cuts': [
      for (final sync in project.linkRegistry.syncs)
        [for (final cut in sync.cuts) cut.value],
    ],
  },
  'labels': {
    for (final MapEntry(key: language, value: words)
        in project.labelWords.shortForms.entries)
      language.name: {
        for (final MapEntry(key: step, value: word) in words.entries)
          step.displayName: word,
      },
    for (final MapEntry(key: correction, value: letters)
        in project.labelWords.suffixes.entries)
      correction.displayName: letters,
  },
  'exports': {
    'cutsLeftOut': [
      for (final cut in project.exportOverrides.excludedCutIds) cut.value,
    ],
    for (final MapEntry(key: cut, value: delta)
        in project.exportOverrides.celsCutDeltas.entries)
      cut.value: {
        'rows': {
          for (final MapEntry(key: row, value: on)
              in delta.layerOverrides.entries)
            row.value: on,
        },
        'celsLeftOut': [
          for (final cel in delta.skippedCels)
            '${cel.row.value}/${cel.cel.value}',
        ],
      },
  },
};

Map<String, Object?> _trackFacts(Track track) => {
  'name': track.name,
  if (track.conte.base case final conte?)
    'conte': [conte.name, conte.opacity, conte.blendMode.name],
  'sounds': [
    for (final row in track.seLayers)
      if (row.timeline.isNotEmpty) _soundRowFacts(row),
  ],
  'transitions': [
    for (final MapEntry(key: at, value: event)
        in track.transitionLayer.instructions.entries)
      [at, event.length, event.instructionId],
  ],
  'cuts': {for (final cut in track.cuts) cut.id.value: _cutFacts(cut)},
};

Map<String, Object?> _soundRowFacts(Layer row) => {
  'name': row.name,
  'lines': _blockFacts(row),
  'clips': [
    for (final clip in row.audioClips)
      [clip.filePath, clip.frameId.value, clip.offsetFrames, clip.gain],
  ],
  'volume': [
    row.seSound.totalVolume,
    for (final frame in _frames) row.seSound.volumeAt(frame.toDouble()),
  ],
  'pan': [
    for (final frame in _frames) row.seSound.panAt(frame.toDouble()),
  ],
  if (row.seNameTag case final tag?)
    'nameTag': [tag.style.fontSize, tag.style.color, tag.showLine],
};

Map<String, Object?> _cutFacts(Cut cut) => {
  'length': [cut.leadingGapFrames, cut.duration],
  'memos': [cut.metadata.memo, cut.metadata.rightMemo, cut.metadata.scene],
  'staff': cut.metadata.staff,
  if (cut.camera.track.isNotEmpty) 'camera': _posesOf(cut.camera.track, cut),
  'guides': [
    for (final guide in cut.guides.guides)
      [
        guide.name,
        guide.visible,
        guide.opacity,
        ...switch (guide.shape) {
          SymmetryShape(:final axis, :final lineCount, :final lineSymmetry) => [
            ..._point(axis.origin),
            axis.angleDegrees,
            lineCount,
            lineSymmetry,
          ],
          PerspectiveShape(:final vanishingPoints, :final eyeLevel) => [
            eyeLevel.angleDegrees,
            for (final point in vanishingPoints)
              switch (point.resolve()) {
                HomogeneousPoint(:final x, :final y, :final w) => [x, y, w],
              },
          ],
          _ => const [],
        },
      ],
  ],
  'rows': {for (final row in cut.layers) row.id.value: _rowFacts(row, cut)},
};

Map<String, Object?> _rowFacts(Layer row, Cut cut) => {
  'name': row.name,
  'kind': row.kind.name,
  if (!row.isVisible) 'hidden': true,
  if (row.opacity != 1) 'opacity': row.opacity,
  if (row.blendMode != LayerBlendMode.normal) 'blend': row.blendMode.name,
  if (!row.mark.isNone) 'label': row.mark.keySlug,
  if (row.folderId case final folder?) 'folder': folder.value,
  if (row.clipsToBelow) 'clips': true,
  if (row.matte case final matte?)
    'matte': [matte.row.value, matte.byLuminance, matte.inverted],
  if (row.layerColor case final color?)
    'color': [color.main, color.sub, color.isOn],
  if (row.attachedToLayerId case final base?)
    'attached': {
      'to': base.value,
      'side': row.attachedPlacement.name,
      'as': row.attachedMode.name,
      'pictures': {
        for (final MapEntry(:key, :value) in row.baseFrameLinks.entries)
          key.value: value.value,
      },
    },
  if (row.conteKey case final key?) 'conte': key.value,
  if (row.mediaReference case final reference?)
    'reference': [
      reference.assetPath,
      reference.pictureSize.width,
      reference.pictureSize.height,
      for (final frame in _frames) ...[
        ..._point(reference.poseAt(frame).center),
        reference.poseAt(frame).scaleX,
        reference.poseAt(frame).rotationDegrees,
      ],
    ],
  if (row.transformTrack.isNotEmpty) 'moves': _posesOf(row.transformTrack, cut),
  if (row.effects.isNotEmpty)
    'effects': [
      for (final effect in row.effects)
        {
          ...effectFactsOf(effect, lanes: _lanesOf(effect), frames: _frames),
          if (effect.plugin case final plugin?)
            'plugin': [plugin.id, plugin.version],
          for (final MapEntry(:key, :value) in effect.layers.entries)
            if (value != null) key: value.value,
          for (final MapEntry(:key, :value) in effect.handDrawn.entries)
            if (value.isNotEmpty)
              key: [
                for (final path in value.keys.values)
                  [
                    for (final point in (path.value as MaskPath).points)
                      ..._point(point),
                  ],
              ],
        },
    ],
  'blocks': _blockFacts(row),
  if (row.instructions.isNotEmpty)
    'directions': [
      for (final MapEntry(key: at, value: event) in row.instructions.entries)
        [
          at,
          event.length,
          event.instructionId,
          event.text,
          event.valueA,
          event.valueB,
          event.strength?.name,
        ],
    ],
};

/// Each block a person laid on [row]: where it stands, the picture it
/// shows, and what is written on it.
List<Object?> _blockFacts(Layer row) {
  final pictures = {for (final frame in row.frames) frame.id: frame};
  return [
    for (final MapEntry(key: at, value: block) in row.timeline.entries)
      if (!block.ghost)
        {
          'at': [at, block.length],
          'shows': block.frameId?.value,
          if (pictures[block.frameId] case final picture?) ...{
            'name': ?picture.name,
            'speaker': ?picture.seName,
            'headMark': ?picture.headMark?.name,
          },
          if (block.breakdownMarks.isNotEmpty)
            'dots': {
              for (final MapEntry(:key, :value) in block.breakdownMarks.entries)
                '$key': value.name,
            },
          if (block.markers.isNotEmpty)
            'markers': {
              for (final MapEntry(:key, :value) in block.markers.entries)
                '$key': [value.text, value.color.name],
            },
          if (!block.startEdge.isNone) 'start': _edge(block.startEdge),
          if (!block.endEdge.isNone) 'end': _edge(block.endEdge),
          if (block.memo case final memo?)
            'memo': [memo.note, memo.actionMemo, memo.inkId],
        },
  ];
}

List<Object?> _edge(TimelineRunEdgeMark edge) => [edge.mode?.name, edge.bound];

List<double> _point(CanvasPoint point) => [point.x, point.y];

/// Where [track] stands at [_frames]. ⚠️A camera's scale has a sample and a
/// test of its own (`carried_up/anicel_v44_camera_scales`): the way between
/// two of its keys is carried up within a pixel, not to the bit.
List<Object?> _posesOf(TransformTrack track, Cut cut) => [
  for (final frame in _frames)
    if (track.resolveAt(
          frameIndex: frame,
          orElse: () => TransformPose(
            center: CanvasPoint(
              x: cut.canvasSize.width / 2,
              y: cut.canvasSize.height / 2,
            ),
          ),
        )
        case final pose)
      [
        ..._point(pose.center),
        if (!identical(track, cut.camera.track)) ...[pose.scaleX, pose.scaleY],
        pose.rotationDegrees,
      ],
];

/// The frames what is keyed is read at: on its keys, and between two.
const _frames = [0, 3, 6];

/// The lanes [effect]'s facts read — those a release has given it, so one
/// a later build adds to a kind is no fact of an older file.
List<String> _lanesOf(LayerEffect effect) => switch (effect.kind) {
  EffectKind.blur => const ['blurriness', 'blurDimensions'],
  EffectKind.fill => const ['fillColor', 'fillOpacity'],
  EffectKind.brightnessContrast => const ['brightness', 'contrast'],
  EffectKind.mask => const ['maskMode', 'maskFeather'],
  EffectKind.plugin => const ['strength'],
  _ => const [],
};

const _trackId = TrackId('public-track');
const _size = celTextTestCanvas;
const _soundPath = 'C:/public/clap.wav';
final _soundCarry = mediaCarryNamed(_soundPath, 'public01');
const _picturePath = 'C:/public/background.png';

/// A sound file of 400 samples, 8 bits at 8 kHz: a quiet ramp over and over.
final Uint8List _soundBytes = () {
  final samples = [for (var i = 0; i < 400; i += 1) 128 + (i % 40) - 20];
  final head = ByteData(44)
    ..setUint32(0, 0x52494646)
    ..setUint32(4, 36 + samples.length, Endian.little)
    ..setUint32(8, 0x57415645)
    ..setUint32(12, 0x666D7420)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, 8000, Endian.little)
    ..setUint32(28, 8000, Endian.little)
    ..setUint16(32, 1, Endian.little)
    ..setUint16(34, 8, Endian.little)
    ..setUint32(36, 0x64617461)
    ..setUint32(40, samples.length, Endian.little);
  return Uint8List.fromList([...head.buffer.asUint8List(), ...samples]);
}();

String _hashOf(List<int> bytes) => '${sha256.convert(bytes)}';

PropertyTrack<double> _ramp(double from, double to) =>
    PropertyTrack<double>.empty().withKey(0, from).withKey(6, to);

Frame _picture(String id, {String? name, InbetweenMark? headMark}) =>
    Frame(id: FrameId(id), duration: 1, name: name, headMark: headMark);

TimelineExposure _shows(String id, int length) =>
    TimelineExposure.drawing(FrameId(id), length: length);

/// A row [id] showing one picture, twelve frames long unless [timeline]
/// says — the picture of [shows], where it is one layer with that row.
Layer _row(
  String id, {
  LayerKind kind = LayerKind.animation,
  String? shows,
  Map<int, TimelineExposure>? timeline,
}) {
  final picture = '${shows ?? id}-1';
  return Layer(
    id: LayerId(id),
    name: id,
    kind: kind,
    frames: [_picture(picture, name: '1')],
    timeline: timeline ?? {0: _shows(picture, 12)},
  );
}

LayerEffect _effect(String id, EffectKind kind) =>
    LayerEffect.defaults(id: EffectId(id), kind: kind);

MaskPath _corners(List<(double, double)> points) =>
    MaskPath([for (final (x, y) in points) CanvasPoint(x: x, y: y)]);

/// The rows of the first cut, bottom to top.
List<Layer> _rows() {
  const base = LayerId('base');
  return [
    _row('photo', kind: LayerKind.image).copyWith(
      mediaReference: MediaReference(
        assetPath: _picturePath,
        pose: TransformPose(
          center: CanvasPoint(x: 100, y: 80),
          scaleX: .5,
          scaleY: .5,
          rotationDegrees: 12,
        ),
        pictureSize: const CanvasSize(width: 320, height: 180),
        fx: TransformTrack(
          keyframes: {
            0: TransformPose(center: CanvasPoint(x: 100, y: 80)),
            6: TransformPose(center: CanvasPoint(x: 160, y: 40)),
          },
        ),
      ),
    ),
    Layer(
      id: const LayerId('folder'),
      name: 'folder',
      kind: LayerKind.folder,
      frames: const [],
      blendMode: LayerBlendMode.multiply,
      opacity: .75,
      effects: [
        _effect('soft', EffectKind.blur).withParameter(
          'blurriness',
          EffectParameter(track: _ramp(2, 8)),
        ),
        _effect('mapped', EffectKind.cameraLensBlur)
            .withLayer('blurMapLayer', const LayerId('clipped')),
      ],
    ),
    _row('in-folder').copyWith(folderId: const LayerId('folder')),
    _row('clipped').copyWith(
      folderId: const LayerId('folder'),
      clipsToBelow: true,
    ),
    _row('matted').copyWith(
      matte: const TrackMatte(
        row: LayerId('in-folder'),
        byLuminance: true,
        inverted: true,
      ),
    ),
    _row('under').copyWith(
      attachedToLayerId: base,
      attachedPlacement: AttachedPlacement.below,
      baseFrameLinks: const {FrameId('base-1'): FrameId('under-1')},
    ),
    Layer(
      id: base,
      name: 'base',
      mark: const LayerMark(
        process: LayerProcess.key,
        revise: LayerRevise.animationDirector,
        take: 2,
      ),
      frames: [
        _picture('base-1', name: '1', headMark: InbetweenMark.one),
        _picture('base-2'),
      ],
      timeline: {
        2: const TimelineExposure.drawing(
          FrameId('base-1'),
          length: 4,
          breakdownMarks: {2: InbetweenMark.two},
          markers: {
            1: BlockMarker(text: 'here', color: RulerMarkerColor.pink),
          },
          startEdge: TimelineRunEdgeMark(mode: TimelineRunEdgeMode.hold),
        ),
        6: const TimelineExposure.drawing(
          FrameId('base-2'),
          length: 2,
          endEdge: TimelineRunEdgeMark(mode: TimelineRunEdgeMode.repeat),
        ),
      },
      transformTrack: TransformTrack(
        keyframes: {
          0: TransformPose(center: CanvasPoint(x: 120, y: 90)),
          6: TransformPose(
            center: CanvasPoint(x: 200, y: 60),
            scaleX: 1.5,
            scaleY: .5,
            rotationDegrees: 30,
          ),
        },
      ),
    ),
    _row('over').copyWith(
      attachedToLayerId: base,
      attachedMode: AttachedMode.free,
      timeline: SplayTreeMap.of({3: _shows('over-1', 5)}),
    ),
    _row('coloured').copyWith(
      layerColor: const LayerColor(main: 0xFF2050C0, sub: 0xFFF0E0B0),
      isVisible: false,
      effects: [
        _effect('window', EffectKind.mask)
            .copyWith(drawn: MaskShape.lasso)
            .withDrawn(
              'maskPath',
              PropertyTrack<DrawnValue>.empty()
                  .withKey(0, _corners([(10, 10), (200, 20), (90, 180)]))
                  .withKey(6, _corners([(30, 10), (220, 60), (60, 200)])),
            )
            .withParameter('maskMode', EffectParameter(value: 1))
            .withParameter('maskFeather', EffectParameter(value: 12)),
        _effect('paint', EffectKind.fill).withColor(
          'fillColor',
          PropertyTrack<int>.empty().withKey(0, 0xFF3060C0),
        ),
        LayerEffect(
          id: const EffectId('installed'),
          kind: EffectKind.plugin,
          plugin: FxPluginDescription(
            id: 'public.sample',
            name: 'Public sample',
            vendor: 'nobody',
            version: '1.0',
            can: const ['gpu'],
            parameters: const [
              EffectParameterSpec(
                id: 'strength',
                label: 'Strength',
                defaultValue: 10,
                minimum: 0,
                maximum: 100,
              ),
            ],
          ),
          parameters: {'strength': EffectParameter(track: _ramp(10, 60))},
        ),
      ],
    ),
    ..._conte('public-a'),
  ];
}

/// The conte of [cut]: a panel whose memo names its handwriting, and a row
/// riding it. The pair's two cuts hold both as one layer each, so they show
/// one picture.
List<Layer> _conte(String cut) => [
  _row(
    '$cut-conte',
    kind: LayerKind.storyboard,
    shows: 'conte',
    timeline: {
      0: TimelineExposure.drawing(
        const FrameId('conte-1'),
        length: 12,
        memo: ExposureMemo(
          note: 'セリフ「行くぞ」',
          actionMemo: '走る\n止まる',
          inkId: '$cut-ink',
        ),
      ),
    },
  ),
  _row(
    '$cut-conte-over',
    kind: LayerKind.storyboard,
    shows: 'conte-over',
  ).copyWith(
    attachedToLayerId: LayerId('$cut-conte'),
    conteKey: const ConteKey('public-over'),
  ),
];

/// A cut [id] with [rows] under the ones it is born with, twelve frames
/// long, its direction row showing [directions].
Cut _cut(
  String id,
  List<Layer> rows, {
  Map<int, TimelineExposure> directions = const {},
}) {
  final bare = createBareCut(cutId: CutId(id), name: id, canvasSize: _size);
  return bare.copyWith(
    duration: 12,
    layers: [
      ...rows,
      for (final layer in bare.layers)
        if (layer.kind == LayerKind.instruction && directions.isNotEmpty)
          layer.copyWith(
            frames: [_picture('pan'), _picture('fog')],
            timeline: directions,
          )
        else
          layer,
    ],
  );
}

/// What the pair's direction rows show, a picture and a writing a block.
const _directions = {
  0: TimelineExposure.drawing(
    FrameId('pan'),
    length: 6,
    instruction: ExposureInstruction(
      instructionId: 'pan',
      valueA: 'A',
      valueB: 'B',
    ),
  ),
  6: TimelineExposure.drawing(
    FrameId('fog'),
    length: 4,
    instruction: ExposureInstruction(
      instructionId: 'fog',
      text: 'ゆっくり',
      strength: InstructionStrength.strong,
    ),
  ),
};

Cut _firstCut() => _cut(
  'public-a',
  _rows(),
  directions: _directions,
).copyWith(
  metadata: const CutMetadata(
    memo: '왼쪽 메모',
    rightMemo: 'right memo',
    scene: '12',
    staff: {'key': '山田'},
  ),
  camera: CutCamera.fromTrack(
    TransformTrack(
      keyframes: {
        0: TransformPose(center: CanvasPoint(x: 500, y: 400)),
        6: TransformPose(
          center: CanvasPoint(x: 560, y: 440),
          rotationDegrees: 8,
        ),
      },
    ),
  ),
  guides: CutGuides(
    guides: [
      DrawingGuide(
        id: const GuideId('mirror'),
        name: 'mirror',
        shape: SymmetryShape(
          axis: GuideAxis(
            origin: CanvasPoint(x: 300, y: 200),
            angleDegrees: 90,
          ),
          lineCount: 4,
          lineSymmetry: false,
        ),
      ),
      DrawingGuide(
        id: const GuideId('room'),
        name: 'room',
        visible: false,
        opacity: .5,
        shape: PerspectiveShape(
          vanishingPoints: [
            VanishingPointAt(CanvasPoint(x: 100, y: 200)),
            VanishingPointTowards(dx: 0, dy: 1),
          ],
          eyeLevel: GuideAxis(
            origin: CanvasPoint(x: 0, y: 200),
            angleDegrees: 2,
          ),
        ),
      ),
    ],
  ),
);

Track _track() {
  final first = createTrackSeLayer(trackId: _trackId, slot: 1);
  return createDefaultTrack(trackId: _trackId, name: 'Film').copyWith(
    cuts: [
      _firstCut(),
      _cut('public-b', [
        _row('in-folder-again', shows: 'in-folder'),
        ..._conte('public-b'),
      ], directions: _directions).copyWith(leadingGapFrames: 3),
    ],
    seLayers: withEnsuredTrackSeLayers(_trackId, [
      first.copyWith(
        frames: [
          Frame(
            id: const FrameId('line'),
            duration: 1,
            name: 'どうする？',
            seName: '太郎',
          ),
        ],
        timeline: SplayTreeMap.of({2: _shows('line', 10)}),
        audioClips: [
          AudioClip(
            filePath: _soundPath,
            frameId: const FrameId('line'),
            offsetFrames: 1,
            gain: .5,
          ),
        ],
        seSound: SeSound(
          totalVolume: .75,
          volume: _ramp(1, .25),
          pan: _ramp(-1, 1),
        ),
        seNameTag: const SeNameTag(
          style: TextCelStyle(fontSize: 30, color: 0xFF102030),
          showLine: false,
        ),
      ),
    ]),
    transitionLayer: createTrackTransitionLayer(_trackId).copyWith(
      instructions: SplayTreeMap.of(const {
        10: InstructionEvent(instructionId: 'ol', length: 4),
      }),
    ),
    conte: TrackConte(
      base: const ConteHead(
        name: 'Conte',
        opacity: .5,
        blendMode: LayerBlendMode.multiply,
      ),
      above: const [
        ConteEntry(
          key: ConteKey('public-over'),
          head: ConteHead(name: 'Over', opacity: .25),
          attachedMode: AttachedMode.synced,
        ),
      ],
    ),
  );
}

Project _project() {
  const second = TrackId('public-track-2');
  final born = createDefaultProject();
  final [timeline] = born.timelines;
  LayerLinkGroup pair(String id, String row, String again) => LayerLinkGroup(
    id: id,
    members: [
      for (final (cut, layer) in [('public-a', row), ('public-b', again)])
        LayerLinkMember(
          trackId: _trackId,
          cutId: CutId(cut),
          layerId: LayerId(layer),
        ),
    ],
  );
  final directions = [
    for (final cut in ['public-a', 'public-b'])
      instructionLayerIdForCut(CutId(cut)).value,
  ];
  return born.copyWith(
    name: 'every kind',
    timelines: [
      ProjectTimeline(
        id: timeline.id,
        number: timeline.number,
        name: 'A part',
        tracks: [_track()],
        trailingFrames: 7,
        rulerMarkers: RulerMarkers.settled(const [
          RulerMarker(
            start: 4,
            length: 3,
            text: 'clap',
            color: RulerMarkerColor.sky,
          ),
        ]),
      ),
      ProjectTimeline(
        id: const TimelineId('public-timeline-2'),
        number: 2,
        name: 'B part',
        tracks: [
          createDefaultTrack(trackId: second, name: 'Other').copyWith(
            cuts: [
              _cut('public-c', [_row('elsewhere')]),
            ],
          ),
        ],
      ),
    ],
    linkRegistry: LayerLinkRegistry(
      groups: [
        pair('public-link', 'in-folder', 'in-folder-again'),
        pair('public-directions', directions.first, directions.last),
        pair('public-conte', 'public-a-conte', 'public-b-conte'),
        pair('public-over', 'public-a-conte-over', 'public-b-conte-over'),
      ],
      syncs: [
        CutSync(
          id: 'public-sync',
          cuts: const [CutId('public-a'), CutId('public-b')],
        ),
      ],
    ),
    labelWords: const LabelWords(
      shortForms: {
        AppLanguage.ja: {LayerProcess.key: '原', LayerRevise.director: '監'},
      },
      suffixes: {
        LayerRevise.animationDirector: ['x', 'y'],
      },
    ),
    mediaAssets: [
      MediaAsset(
        path: _soundPath,
        name: 'clap',
        carriedAs: (token: _soundCarry, modified: null),
      ),
      MediaAsset(
        path: _picturePath,
        name: 'background',
        kind: MediaAssetKind.image,
      ),
    ],
    exportOverrides: ExportProjectOverrides(
      excludedCutIds: {const CutId('public-b')},
      celsCutDeltas: {
        const CutId('public-a'): ExportCelsCutDelta(
          layerOverrides: {const LayerId('photo'): false},
          skippedCels: {
            (row: const LayerId('base'), cel: const FrameId('base-2')),
          },
        ),
      },
    ),
  );
}

/// A picture for every drawing [project] lists, no two alike and one two
/// linked rows share kept once, by the first cut's row — and the
/// handwriting on a panel of the conte and on a page of the timesheet.
Map<BrushFrameKey, BitmapSurface> _cels(Project project) {
  final seen = <FrameId>{};
  final keys = [
    for (final track in project.tracksOfEveryTimeline)
      for (final cut in track.cuts)
        for (final row in cut.layers)
          if (row.mediaReference == null)
            for (final frame in row.frames)
              if (seen.add(frame.id))
                BrushFrameKey(
                  projectId: project.id,
                  trackId: track.id,
                  cutId: cut.id,
                  layerId: row.id,
                  pictureId: PictureId.first(frame.id),
                ),
    conteInkRowKey(const CutId('public-a'), 'public-a-ink'),
    timesheetInkPageKey(const CutId('public-a'), 0),
  ];
  return {
    for (final (n, key) in keys.indexed)
      key: drawingOf({
        TileCoord(x: n % 4, y: n ~/ 4 % 4): tileOf({
          for (var x = 0; x < 40; x += 1)
            (x, (x * 3 + n) % celTextTestTileSize): [n * 9, x * 5, 90, 255],
        }),
      }),
  };
}
