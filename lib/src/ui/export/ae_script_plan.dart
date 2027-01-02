import 'dart:collection';

import 'package:collection/collection.dart' show IterableExtension;

import '../../models/attached_layer_resolve.dart'
    show attachedRowAsShown, fxCarrierOf;
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/export_cel_kind.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/import/import_warning.dart'
    show
        ImportWarning,
        borderTypeAsBlack,
        borderTypeAsRepeatEdgePixels,
        clippingNotApplied,
        gradientMapAsTritone,
        layerEffectsNotApplied,
        lensBlurAsHardAndWhite,
        maskModeAsItOpens,
        passThroughNotApplied,
        trackMatteNotApplied,
        vignetteAsCircle;
import '../../models/layer.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/layer_effect.dart';
import '../../models/layer_folder.dart';
import '../../models/layer_id.dart';
import '../../models/project.dart';
import '../../models/project_frame_rate.dart';
import '../../models/timeline_coverage.dart';
import '../../models/timeline_exposure.dart';
import '../../models/track_matte_resolve.dart' show trackMatteOf;
import '../../services/commands/link_mirror.dart'
    show linkCounterpartIn, linkedCutGroupInTrackOrder;
import '../../services/cut_frame_composite_plan.dart'
    show
        ClipPlaced,
        chainWornBy,
        clipTargetOf,
        folderIsolates,
        folderNeedsCompositeBuffer,
        layerColorShownBy,
        layerOwnPlacementAt,
        resolveAnimatedOpacityAt,
        resolveFolderOpacityAt;
import '../../services/export/ae_effects.dart';
import '../../services/export/ae_script.dart';
import '../canvas/canvas_look.dart' show CanvasCamera;
import 'ae_keyframe_data.dart' show aeCameraSampleOf;
import 'export_cel_group_plan.dart';
import 'export_cels_selection.dart' show exportCelKindOf;
import 'export_plan.dart' show claimedOutputName, sanitizeExportFileComponent;

/// The After Effects project [plan]'s cels are laid into — the AE Script
/// tab's script (ae-script-export).
///
/// 🗣️ae-script-export-Q1 (유저 2026-10-15): a cut is TWO comps — 「카메라용
/// 컴포지션(카메라 해상도 크기의 컴포지션,그안에 소재 컴포지션있음), 그리고 소재
/// 컴포지션(캔버스 사이즈의 컴포지션. 여기에 원본 그림이 들어감)」. In the
/// canvas comp, a row's cels are ONE layer: a comp of its cels a frame each,
/// shown a cel at a time by Time Remap hold keys where the row's blocks say
/// — 🗣️유저 2026-07-25 「일반적으로 타임리맵」, a layer a block turned down.
/// A folder that passes its rows through is a null they are parented to;
/// one the app composites in a buffer ([folderNeedsCompositeBuffer]) is
/// a comp of its own, and an adjustment row an adjustment layer. Q2
/// 「날것으로 — 이펙트 없이」 and Q5 「앱 계산은 앱 것 — AE 탭은 가장 가까운
/// AE 이펙트로」: a cel is its drawing alone, and an effect AE has a kin of
/// is that AE effect on the layer ([aeEffectOf]); one it has none of is
/// not carried.
/// Q4 「넣는다 — 앱이 놓은 그대로 WAV 로」: the camera comp sounds the cut.
/// Q3 「AE 가이드 레이어로 따로」: a direction row and the camera's path are
/// guides of the canvas comp — seen while working, never rendered.
///
/// A transform is the app's own, AE's order (`layerPoseMatrix`): anchor,
/// scale, turn, position — a folder's over its rows' by parenting. Values
/// are baked a frame each ([AeChannel]) and keyed where they change, the
/// camera's precedent ([aeCameraSampleOf]): AE's own interpolation between
/// the app's keys is not the app's.
///
/// What a row's cel already holds is not laid again: its static opacity
/// and the rows riding it are in its picture (`renderCelGroup`), so its
/// layer carries the transform's animated opacity alone. The colour a row
/// shows in is in none of [plan]'s ([AeCelPlan]).
///
/// [runOf] is how a cut's comps run ([AeCutRun]). [camera] is the camera
/// the render looks through. The script's name and rate are the caller's
/// ([AeScript]).
List<AeComp> aeCompsOf({
  required Project project,
  required AeCelPlan plan,
  required CanvasCamera camera,
  required AeCutRun Function(Cut cut) runOf,
}) {
  final comps = <AeComp>[];
  final banks = <CutId, Map<LayerId, _Bank>>{};
  for (final (:listed, :cut) in _laidCuts(project, plan)) {
    final listedBanks = banks.putIfAbsent(
      listed.id,
      () => _banksOf(listed, plan, comps),
    );
    final run = runOf(cut);
    final laying = _CanvasLaying(
      cut: cut,
      frames: run.frames,
      rate: project.frameRate,
      banks: _banksIn(cut, project, listed, listedBanks),
      comps: comps,
    );
    final (:layers, :mattes, :maps) = laying.stack(null);
    final canvas = AeComp(
      name: '${cut.name} canvas',
      width: cut.canvasSize.width,
      height: cut.canvasSize.height,
      frames: run.frames,
      layers: [
        ...layers,
        if (run.cameraPath case final path?)
          AeLayer(
            name: path,
            source: AeStill(path: path, frame: 0, length: run.frames),
            guide: true,
          ),
      ],
      mattes: mattes,
      maps: maps,
      leftOut: [...laying.leftOut],
    );
    comps
      ..add(canvas)
      ..add(_cameraComp(cut, canvas, camera, sound: run.sound));
  }
  return comps;
}

/// What [comps] left out of After Effects, by the layer it is of, once a
/// layer — said when the export ends, as a PSD's reader says what it could
/// not bring in (🗣️I-117-Q2): what a row wears it is not handed
/// ([AeComp.leftOut]), and what it took as the nearest it has of what it
/// has none of ([AeNearer]).
List<ImportWarning> aeLeftOutOf(List<AeComp> comps) => {
  for (final comp in comps) ...[
    for (final (:row, :what) in comp.leftOut)
      switch (what) {
        AeLeftOut.effect => layerEffectsNotApplied(row),
        AeLeftOut.clipping => clippingNotApplied(row),
        AeLeftOut.matte => trackMatteNotApplied(row),
        AeLeftOut.passing => passThroughNotApplied(row),
      },
    for (final layer in comp.layers)
      for (final nearer in [
        for (final mask in layer.masks) ...mask.nearer,
        for (final effect in layer.effects) ...effect.nearer,
      ])
        switch (nearer) {
          AeNearer.edgeAsRepeated => borderTypeAsRepeatEdgePixels(layer.name),
          AeNearer.edgeAsBlack => borderTypeAsBlack(layer.name),
          AeNearer.maskHeldAsItOpens => maskModeAsItOpens(layer.name),
          AeNearer.ellipseAsCircle => vignetteAsCircle(layer.name),
          AeNearer.stripAsThreeColours => gradientMapAsTritone(layer.name),
          AeNearer.lensAsHardAndWhite => lensBlurAsHardAndWhite(layer.name),
        },
  ],
}.toList();

/// A cut as its comps run: [frames] long — its sheet's rows, the のりしろ an
/// O.L asks included, as its XDTS (`cutSheetFrameCount`) — the sound heard
/// along them, and its camera's path drawn over its canvas: each a file
/// beside the script, or null where the cut has none.
typedef AeCutRun = ({int frames, String? sound, String? cameraPath});

/// A cel plan as the AE Script tab writes its cels and its script lays them
/// ([aeCompsOf]): 🚨NO CEL OF IT HOLDS THE COLOUR ITS ROW SHOWS IN. That is
/// the script's to lay, on the row's layer ([aeLayerColorOf]) — after the
/// chain the row wears, as the app lays it, and After Effects' to change.
///
/// So a stack with a row in a colour goes out a file a row ([_RowsApart]),
/// each laid as a row of its own, which the app has it as: a row riding
/// another wears that one's chain and transform, and a colour, a blend and
/// a strength of its own. One picture of them all would take the base's
/// colour over what rides it. A stack that is one picture a cel is one
/// file a cel, as the Cels tab makes it (Q1 「셀부분 선택하는 동작은 셀 탭
/// 그대로」).
///
/// 🐞So does a stack with a row that keeps a time of its own
/// ([celsRideTheAxis]) — a FREE attach row (card
/// a-free-attachs-own-timing-is-lost-in-after-effects, 2026-12-23): the
/// Cels tab's file is what is up where the cel first shows (유저 2026-09-09
/// 「여럿이면 기준을 따르고」), and a script lays the cut as it plays. Its
/// drawing changing while its base's cel is held changed nothing in After
/// Effects, and no file held the ones after the first.
///
/// ↩️The cels held their rows' colours and the script laid the base's again
/// (2026-12-20 till 12-23): black lines in red over white came out 54 of
/// 255 off (검증, 69 cells beside the app's). Left in the cels alone, a
/// colour lies under the chain it lies over in the app — 138 off behind a
/// Tint.
extension type AeCelPlan._(ExportCelGroupPlan _plan)
    implements ExportCelGroupPlan {
  factory AeCelPlan.of(Project project, ExportCelGroupPlan plan) {
    final taken = {for (final cel in plan.writtenCels) _onDisk(cel.fileName)};
    return AeCelPlan._withSheets(plan, [
      for (final stack
          in plan.sheets
              .groupListsBy((sheet) => (sheet.cut.id, sheet.row.id))
              .values)
        if (stack.any((sheet) => _isNoOnePicture(sheet.look)))
          ..._RowsApart(project, stack, taken).sheets
        else
          ...stack,
    ]);
  }

  AeCelPlan._withSheets(ExportCelGroupPlan plan, List<ExportCelSheet> sheets)
    : this._(ExportCelGroupPlan(sheets: sheets, documents: plan.documents));

  /// Whether [cel] in one file is not what the app shows of it: a row of it
  /// is in a colour, or keeps a time of its own.
  static bool _isNoOnePicture(ExportCelGroupTask cel) => cel.members.any(
    (row) =>
        layerColorShownBy(row) != null || !celsRideTheAxis(row, cel.baseLayer),
  );

  /// This plan as its script lays it: a cel [wrote] holds no file of
  /// refused, no picture. The run writes no file for a cel none of whose
  /// rows has artwork, though the plan planned it — a direction's block with
  /// no drawing, a frame drawn on by nothing — and After Effects stops the
  /// whole script at a file that is not there (2026-10-30, a direction row
  /// with no drawing).
  AeCelPlan laid(Set<String> wrote) => AeCelPlan._withSheets(_plan, [
    for (final sheet in sheets)
      if (!sheet.written || wrote.contains(sheet.fileName))
        sheet
      else
        ExportCelSheet(
          cut: sheet.cut,
          row: sheet.row,
          frame: sheet.frame,
          celName: sheet.celName,
          word: sheet.word,
          look: sheet.look,
          refused: ExportCelRefusal.noPicture,
        ),
  ]);
}

/// [fileName] as the disk tells names apart.
String _onDisk(String fileName) => fileName.toLowerCase();

/// A stack of the list as a file a row ([AeCelPlan]), each in no colour:
/// the row that numbers its cels, and the ones that ride it, by the cels
/// the list writes ([_ofTheList]); a row that keeps a time of its own by
/// the drawings it shows ([_ofItsOwnTime]). A file is the cel's own name
/// for the row that numbers it or the only one, and that name with the
/// row's beside it otherwise, past every name [taken] holds.
class _RowsApart {
  _RowsApart(this.project, this.listed, this.taken);

  final Project project;

  /// The stack's sheets, on the row that numbers its cels.
  final List<ExportCelSheet> listed;

  final Set<String> taken;

  Cut get _cut => listed.first.cut;

  Layer get _axis => listed.first.row;

  /// The cels the hand turned off: while one is up, no row of the stack
  /// shows ([_CanvasLaying._holdsOf]).
  late final Set<FrameId> _off = {
    for (final sheet in listed)
      if (sheet.skipped) sheet.frame.id,
  };

  late final Map<FrameId, ExportCelSheet> _written = {
    for (final sheet in listed)
      if (sheet.written) sheet.frame.id: sheet,
  };

  /// The rows the stack's cels are of, bottom-up, as the list's cut has them.
  late final List<Layer> _rows = () {
    final ids = {
      for (final sheet in _written.values)
        for (final member in sheet.look.members)
          _counterpart(project, sheet.look.cut, member.id, _cut),
    };
    return [
      for (final row in _cut.layers)
        if (ids.contains(row.id)) row,
    ];
  }();

  /// The rows' sheets, bottom-up, past the ones of the list no file is
  /// written for.
  Iterable<ExportCelSheet> get sheets => [
    for (final sheet in listed)
      if (!sheet.written) sheet,
    for (final row in _rows)
      ...celsRideTheAxis(row, _axis) ? _ofTheList(row) : _ofItsOwnTime(row),
  ];

  /// What [row] shows of each cel the list writes, in the cut that shows it.
  Iterable<ExportCelSheet> _ofTheList(Layer row) sync* {
    for (final sheet in _written.values) {
      final cel = sheet.look;
      final there = _rowIn(cel.cut, row);
      final at = cel.members.indexWhere((member) => member.id == there?.id);
      if (there == null || at < 0) {
        continue;
      }
      if (cel.memberFrames[at] case final frame?) {
        yield _alone(
          row,
          (
            cut: cel.cut,
            row: attachedRowAsShown(there, cel.cut.layers),
            frame: frame,
          ),
          celName: sheet.celName,
          fileName: row.id == _axis.id || _rows.length == 1
              ? cel.fileName
              : _claimedBeside(cel.fileName, row),
        );
      }
    }
  }

  /// The drawings [row] shows, each once: as the first cut of the group to
  /// show it does, and named by the cel it is first seen with — the stack's
  /// first where that is none the list writes. One seen with cels the hand
  /// turned off alone goes with them.
  Iterable<ExportCelSheet> _ofItsOwnTime(Layer row) sync* {
    final met = <FrameId>{};
    for (final cut in linkedCutGroupInTrackOrder(project, cutId: _cut.id)) {
      final there = _rowIn(cut, row);
      final axis = _rowIn(cut, _axis);
      if (there == null || axis == null) {
        continue;
      }
      final shown = attachedRowAsShown(there, cut.layers);
      for (final block in drawingBlocks(shown.timeline)) {
        final frame = shown.frameById(block.frameId);
        final seen = _firstSeen(block, axis);
        if (frame == null || seen == null || !met.add(frame.id)) {
          continue;
        }
        final cel =
            _written[exposedFrameIdAt(axis.timeline, seen)] ??
            _written.values.first;
        yield _alone(
          row,
          (cut: cut, row: shown, frame: frame),
          celName: frame.celNumber ?? '',
          fileName: _claimedBeside(cel.fileName, row),
        );
      }
    }
  }

  /// Where [block] is first seen: past the cels of [axis] the hand turned
  /// off — null where that is all of it.
  int? _firstSeen(TimelineDrawingBlock block, Layer axis) {
    for (var at = block.startIndex; at < block.endIndexExclusive; at += 1) {
      if (!_off.contains(exposedFrameIdAt(axis.timeline, at))) {
        return at;
      }
    }
    return null;
  }

  Layer? _rowIn(Cut cut, Layer row) =>
      switch (_counterpart(project, _cut, row.id, cut)) {
        final id? => cut.layers.byId(id),
        null => null,
      };

  /// A drawing of [row] by itself, in no colour, as the cut and the row of
  /// it that show it do: [shown].
  ExportCelSheet _alone(
    Layer row,
    ({Cut cut, Layer row, Frame frame}) shown, {
    required String celName,
    required String fileName,
  }) => ExportCelSheet(
    cut: _cut,
    row: row,
    frame: shown.frame,
    celName: celName,
    word: celName,
    look: ExportCelGroupTask(
      cut: shown.cut,
      baseLayer: shown.row,
      listedUnder: (cut: _cut, axis: _axis),
      members: [shown.row.copyWith(layerColor: null)],
      memberFrames: [shown.frame],
      baseFrame: shown.frame,
      celName: celName,
      fileName: fileName,
    ),
  );

  /// [fileName] with [row]'s name after it — `A1.png` · `A1_shadow.png` —
  /// or its first bump no other file has.
  String _claimedBeside(String fileName, Layer row) {
    final dot = fileName.lastIndexOf('.');
    return claimedOutputName(
      '${fileName.substring(0, dot)}_'
      '${sanitizeExportFileComponent(row.name)}${fileName.substring(dot)}',
      taken,
      keyOf: _onDisk,
    );
  }
}

/// The cuts [aeCompsOf] lays a camera comp for, in its order — the ones a
/// caller writes a sound for.
Iterable<Cut> aeCutsOf(Project project, ExportCelGroupPlan plan) => [
  for (final (:cut, listed: _) in _laidCuts(project, plan)) cut,
];

/// Each cut the plan lists cels in, then the cuts linked to it in track
/// order, each once — with the listed cut whose cels it shows.
Iterable<({Cut listed, Cut cut})> _laidCuts(
  Project project,
  ExportCelGroupPlan plan,
) sync* {
  final laid = <CutId>{};
  for (final listed in _listedCuts(plan)) {
    for (final cut in linkedCutGroupInTrackOrder(project, cutId: listed.id)) {
      if (laid.add(cut.id)) {
        yield (listed: listed, cut: cut);
      }
    }
  }
}

/// The cuts the plan lists cels in, in its order.
Iterable<Cut> _listedCuts(ExportCelGroupPlan plan) {
  final seen = <CutId>{};
  return [
    for (final sheet in plan.sheets)
      if (seen.add(sheet.cut.id)) sheet.cut,
  ];
}

/// [axis] of [listed] as [cut] has it: itself, or its link there.
LayerId? _counterpart(Project project, Cut listed, LayerId axis, Cut cut) =>
    cut.id == listed.id
    ? axis
    : linkCounterpartIn(
        project,
        cutId: listed.id,
        layerId: axis,
        targetCutId: cut.id,
      );

/// One row's cels as a comp: each written cel a frame, in the order the
/// plan meets them, and a last frame of nothing for where none shows — by
/// the drawing the row shows. [axis] is the row the list has them on, itself
/// or the one that numbers its stack: while a cel of it that is [off] is up,
/// nothing of the stack shows.
typedef _Bank = ({
  AeComp comp,
  LayerId axis,
  Set<FrameId> off,
  Map<FrameId, int> frameOf,
});

/// A row a comp lays, and how: its layer, given the nulls of the comp it is
/// laid in by folder.
typedef _Shown = (Layer, AeLayer Function(Map<LayerId, AeLayer> nulls));

/// The rows the effects [row] of [cut] wears read, those switched on.
Set<LayerId> _readBy(Cut cut, Layer row) => {
  for (final effect in effectsAsTheyAct(
    row.kind.groupsLayers || row.kind.filtersBelow
        ? row.effects
        : chainWornBy(cut, row),
  ))
    if (effect.enabled) ...effect.layers.values.nonNulls,
};

/// What a comp of the cut's rows is made of ([AeComp]).
typedef _Stack = ({
  List<AeLayer> layers,
  List<AeMatte> mattes,
  Map<LayerId, AeLayer> maps,
});

/// [banks] of [listed], by the rows of [cut] they are in it.
Map<LayerId, _Bank> _banksIn(
  Cut cut,
  Project project,
  Cut listed,
  Map<LayerId, _Bank> banks,
) => {
  for (final MapEntry(key: row, value: bank) in banks.entries)
    if (_counterpart(project, listed, bank.axis, cut) case final axis?)
      ?_counterpart(project, listed, row, cut): (
        comp: bank.comp,
        axis: axis,
        off: bank.off,
        frameOf: bank.frameOf,
      ),
};

/// The cel comp of every row [listed] lists cels on — made into [comps]
/// as they are met. A row with no cel written has none.
Map<LayerId, _Bank> _banksOf(
  Cut listed,
  ExportCelGroupPlan plan,
  List<AeComp> comps,
) {
  final cels = <LayerId, List<ExportCelSheet>>{};
  final off = <LayerId, Set<FrameId>>{};
  for (final sheet in plan.sheets) {
    if (sheet.cut.id != listed.id) {
      continue;
    }
    if (sheet.skipped) {
      off.putIfAbsent(sheet.row.id, () => {}).add(sheet.frame.id);
    }
    if (sheet.written) {
      cels.putIfAbsent(sheet.row.id, () => []).add(sheet);
    }
  }
  return {
    for (final MapEntry(key: id, value: sheets) in cels.entries)
      id: _bank(sheets, comps, off: off),
  };
}

/// The written [sheets] of one row as its cel comp, made into [comps]. [off]
/// is the cels the hand turned off, by the row the list has them on.
_Bank _bank(
  List<ExportCelSheet> sheets,
  List<AeComp> comps, {
  required Map<LayerId, Set<FrameId>> off,
}) {
  final ExportCelSheet(:row, cut: listed, :look) = sheets.first;
  final comp = AeComp(
    name: '${row.name} cels',
    width: listed.canvasSize.width,
    height: listed.canvasSize.height,
    frames: sheets.length + 1,
    tucked: true,
    layers: [
      for (var frame = 0; frame < sheets.length; frame += 1)
        AeLayer(
          name: sheets[frame].fullName,
          source: AeStill(path: sheets[frame].fileName, frame: frame),
        ),
    ],
  );
  comps.add(comp);
  final axis = look.bundleAxis.id;
  return (
    comp: comp,
    axis: axis,
    off: off[axis] ?? const {},
    frameOf: {
      for (var frame = 0; frame < sheets.length; frame += 1)
        sheets[frame].frame.id: frame,
    },
  );
}

/// [cut]'s camera comp: the camera's frame, looking at [canvas] where the
/// camera stands — anchored at its centre, turned and scaled against it
/// ([aeCameraSampleOf]) — over the cut's [sound], if it has one.
AeComp _cameraComp(
  Cut cut,
  AeComp canvas,
  CanvasCamera camera, {
  required String? sound,
}) {
  final frameSize = camera.frameSize;
  final samples = [
    for (var frame = 0; frame < canvas.frames; frame += 1)
      aeCameraSampleOf(frame, camera.poseOf(cut, frame)),
  ];
  return AeComp(
    name: cut.name,
    width: frameSize.width,
    height: frameSize.height,
    frames: canvas.frames,
    layers: [
      if (sound != null) AeLayer(name: sound, source: AeSound(sound)),
      AeLayer(
        name: canvas.name,
        source: AeCompSource(canvas),
        transform: AeTransform(
          anchor: AeChannel.sampled(
            samples.length,
            (frame) => [samples[frame].anchorX, samples[frame].anchorY],
          ),
          position: AeChannel.still([
            frameSize.width / 2,
            frameSize.height / 2,
          ]),
          scale: AeChannel.sampled(
            samples.length,
            (frame) => [
              samples[frame].scalePercent,
              samples[frame].scalePercent,
            ],
          ),
          rotation: AeChannel.sampled(
            samples.length,
            (frame) => [samples[frame].rotationDegrees],
          ),
          opacity: const AeChannel.still([100]),
        ),
      ),
    ],
  );
}

/// One cut's canvas comp as it is laid: the cut, how long it runs, the cel
/// comp of each of its rows that has one, and the script's comps, which a
/// folder's comp joins.
class _CanvasLaying {
  _CanvasLaying({
    required this.cut,
    required this.frames,
    required this.rate,
    required this.banks,
    required this.comps,
  });

  final Cut cut;
  final int frames;
  final ProjectFrameRate rate;
  final Map<LayerId, _Bank> banks;
  final List<AeComp> comps;

  final Map<LayerId, bool> _isolates = {};

  /// What the cut's rows wear that After Effects is not handed, by the row
  /// ([AeLeftOut]) — an effect it has no kin of, switched on so the app
  /// draws it, on a row laid or, an adjustment row of nothing else, not; a
  /// laid row's clip — said when the export ends as a PSD's rows say theirs
  /// (`ExportFrameRenderer.leftOutOfRows`, 🗣️I-117-Q2).
  final Set<({String row, AeLeftOut what})> leftOut = {};

  /// The rows that lend another their shape ([trackMatteOf]).
  late final Set<LayerId> _lent = {
    for (final row in cut.layers) ?trackMatteOf(cut.layers, row)?.row,
  };

  /// Whether [folder] is a comp of its own — the app composites it in a
  /// buffer at any frame of this one, or it is seen as a matte alone, read
  /// as one picture: only a layer can be another's.
  bool _isolated(Layer folder) => _isolates.putIfAbsent(
    folder.id,
    () =>
        !cut.layers.rowVisible(folder) && _lent.contains(folder.id) ||
        Iterable<int>.generate(frames).any(
          (frame) => folderNeedsCompositeBuffer(
            cut: cut,
            folder: folder,
            frameIndex: frame,
          ),
        ),
  );

  /// Whether [folder], a comp of its own, passes through in the app a row
  /// that blends with what lies below it, or an adjustment — at less than
  /// its whole strength (`CompositePassing`) —, which the comp keeps in.
  bool _keepsInWhatItPasses(Layer folder) =>
      cut.layers.rowVisible(folder) &&
      Iterable<int>.generate(frames).any(
        (frame) =>
            !folderIsolates(cut: cut, folder: folder, frameIndex: frame),
      ) &&
      cut.layers.any(
        (row) =>
            _homeOf(row) == folder.id &&
            _onInItsComp(row) &&
            (row.kind.filtersBelow
                ? _adjustmentLayer(row).effects.isNotEmpty
                : row.blendMode.needsItsBackdrop),
      );

  /// The folders between [row] and the comp it is laid in, nearest first:
  /// the ones that pass it through, up to the first that does not — or to
  /// the top. Each at full strength: one below it is a picture of its own
  /// ([folderNeedsCompositeBuffer]).
  List<Layer> _passedBy(Layer row) {
    final passed = <Layer>[];
    for (final folder in cut.layers.ancestryOf(row.folderId)) {
      if (_isolated(folder)) {
        break;
      }
      passed.add(folder);
    }
    return passed;
  }

  /// The folder whose comp [row] is laid in — its nearest ancestor that is
  /// a picture of its own — or null for the canvas comp.
  LayerId? _homeOf(Layer row) {
    for (final folder in cut.layers.ancestryOf(row.folderId)) {
      if (_isolated(folder)) {
        return folder.id;
      }
    }
    return null;
  }

  /// Whether [row]'s layer is on in the comp it is laid in: its own eye, and
  /// those of the folders that pass it through there.
  ///
  /// 🚨NOT THE EYE OF THE FOLDER WHOSE COMP THAT IS (card a-lent-folder-is-
  /// empty-in-after-effects): the layer the comp is laid as holds it, or the
  /// folder lends its shape with its eye off. ↩️Every folder above was asked:
  /// a lent folder's comp was empty in After Effects, and what it cut was
  /// nowhere (관제 2026-12-20, its pixels beside the app's).
  bool _onInItsComp(Layer row) =>
      cut.layers.rowVisible(row, within: _homeOf(row));

  /// The layers of the comp [home] is — the canvas comp for null — bottom-up:
  /// the nulls of the folders that pass rows through first (AE moves them
  /// on top), then each row with cels here, each folder comp and each
  /// clipping group's comp ([_clipLayer]), where the cut stacks them — which
  /// of them another is shown through, and what their effects read
  /// ([_mapsOf]).
  _Stack stack(LayerId? home) {
    final shown = <_Shown>[];
    for (final row in cut.layers) {
      if (_homeOf(row) != home) {
        continue;
      }
      if (row.kind.groupsLayers) {
        if (_isolated(row)) {
          final inner = stack(row.id);
          if (inner.layers.isNotEmpty) {
            if (_keepsInWhatItPasses(row)) {
              leftOut.add((row: row.name, what: AeLeftOut.passing));
            }
            final comp = _part(row.name, inner);
            shown.add((row, (nulls) => _folderLayer(row, comp, nulls)));
          }
        }
        continue;
      }
      if (row.kind.filtersBelow) {
        final adjustment = _adjustmentLayer(row);
        if (adjustment.effects.isNotEmpty) {
          shown.add((row, (_) => adjustment));
        }
        continue;
      }
      final bank = banks[row.id];
      if (bank != null) {
        final holds = _holdsOf(row, bank);
        if (holds != null) {
          shown.add((row, (nulls) => _celLayer(row, bank, holds, nulls)));
        }
      }
    }
    final (:alone, :onto) = _clipGroupsOf(shown);
    // A group's comp lays the nulls its rows are under in it, and what their
    // effects read.
    final standing = [
      for (final (row, _) in alone)
        if (!onto.containsKey(row.id)) row,
    ];
    final (:nulls, :order) = _nullsOf(standing);
    final maps = _mapsOf(standing, shown);
    final laid = {
      for (final (row, lay) in alone)
        row.id: switch (onto[row.id]) {
          final clipped? => _clipLayer((row, lay), clipped, shown),
          null => lay(nulls),
        },
    };
    return (
      layers: [...order, ...maps.values, ...laid.values],
      mattes: _mattesOf([for (final (row, _) in alone) row], laid),
      maps: maps,
    );
  }

  /// What the effects of [rows] read of the rows [shown] in their comp, by
  /// the row read: each a layer switched off, of a comp of that row alone as
  /// it shows by itself — After Effects reads a layer before its effects and
  /// its transform, and the app after them (🗣️I-132-Q21 a · Q24 b). One that
  /// reads a row of the cut the comp shows none of is said.
  Map<LayerId, AeLayer> _mapsOf(Iterable<Layer> rows, List<_Shown> shown) {
    final maps = <LayerId, AeLayer>{};
    for (final row in rows) {
      for (final id in _readBy(cut, row)) {
        final read = shown.where((entry) => entry.$1.id == id).firstOrNull;
        if (read != null) {
          maps[id] ??= AeLayer(
            name: '${read.$1.name} map',
            source: AeCompSource(_mapComps[id] ??= _mapComp(read)),
            enabled: false,
            transform: _whole(opacity: const AeChannel.still([100])),
          );
        } else if (cut.layers.byId(id) != null) {
          leftOut.add((row: row.name, what: AeLeftOut.effect));
        }
      }
    }
    return maps;
  }

  final Map<LayerId, AeComp> _mapComps = {};

  AeComp _mapComp(_Shown read) {
    final (row, lay) = read;
    final (:nulls, :order) = _nullsOf([row]);
    final alone = lay(nulls).copyWith(
      blend: LayerBlendMode.normal,
      enabled: true,
      guide: false,
    );
    return _part(
      '${row.name} map',
      (layers: [...order, alone], mattes: const [], maps: const {}),
    );
  }

  /// [shown] by the clip law (I-92, [clipTargetOf]): the rows laid by
  /// themselves — a clip's base among them — and, by its base, the rows
  /// clipped to it, bottom-up. A row that clips to what paints nothing is
  /// in neither: the app paints it nowhere. One clipped to a row this comp
  /// lays nothing of is laid by itself, whole, and said.
  ({List<_Shown> alone, Map<LayerId, List<_Shown>> onto}) _clipGroupsOf(
    List<_Shown> shown,
  ) {
    final here = {for (final (row, _) in shown) row.id};
    final alone = <_Shown>[];
    final onto = <LayerId, List<_Shown>>{};
    for (final entry in shown) {
      final (row, _) = entry;
      switch (clipTargetOf(cut, row)) {
        case (placed: ClipPlaced.alone, base: _):
          alone.add(entry);
        case (placed: ClipPlaced.clipped, base: final base?)
            when here.contains(base.id):
          onto.putIfAbsent(base.id, () => []).add(entry);
        case (placed: ClipPlaced.clipped, base: _):
          leftOut.add((row: row.name, what: AeLeftOut.clipping));
          alone.add(entry);
        case (placed: ClipPlaced.nowhere, base: _):
          break;
      }
    }
    return (alone: alone, onto: onto);
  }

  /// The nulls of the folders that pass [rows] through, each once, each
  /// before the folders it passes through: by folder, and in the order
  /// they are made.
  ({Map<LayerId, AeLayer> nulls, List<AeLayer> order}) _nullsOf(
    Iterable<Layer> rows,
  ) {
    final nulls = <LayerId, AeLayer>{};
    final order = <AeLayer>[];
    for (final row in rows) {
      for (final folder in _passedBy(row).reversed) {
        if (!nulls.containsKey(folder.id)) {
          final made = _nullOf(folder, nulls);
          nulls[folder.id] = made;
          order.add(made);
        }
      }
    }
    return (nulls: nulls, order: order);
  }

  /// Which of [rows], laid as [laid] has them, is shown through which layer
  /// ([trackMatteOf]) — one whose matte's row [laid] has no layer of is
  /// said.
  List<AeMatte> _mattesOf(Iterable<Layer> rows, Map<LayerId, AeLayer> laid) {
    final mattes = <AeMatte>[];
    for (final row in rows) {
      final matte = trackMatteOf(cut.layers, row);
      if (matte == null) {
        continue;
      }
      if (laid[matte.row] case final by?) {
        mattes.add((
          layer: laid[row.id]!,
          by: by,
          luminance: matte.byLuminance,
          inverted: matte.inverted,
        ));
      } else {
        leftOut.add((row: row.name, what: AeLeftOut.matte));
      }
    }
    return mattes;
  }

  /// A CLIPPING GROUP (I-92) as After Effects lays one, the app's own way
  /// ([CompositeClip], Photoshop's law): the base's whole colour
  /// ([CompositeOpaque]) at the foot of a comp, the rows [clipped] to it
  /// over that in their blends, and the base again on top, cutting it all
  /// by its alpha once. The group is laid where the base stood, at the
  /// base's strength, blend and eye.
  ///
  /// 🔬Measured in After Effects 2027 beside the app (관제 2026-12-22, 70
  /// cells): within 5 of 255 but for a hard mix's threshold. ↩️Each clipped
  /// row preserved the transparency under it (T): right in normal, but a
  /// blend was let through whole where the base is half there — 20 to 38
  /// off along its edge, 89 in saturation.
  ///
  /// A clipped row's matte whose row is not of the group is that row laid
  /// again in the comp, its eye off — a matte is a layer of the comp it
  /// cuts in ([AeComp.mattes]). The base's matte stays on the group's
  /// layer: cutting the base cuts all that is laid over it by its alpha, so
  /// the group cut once is the same picture.
  AeLayer _clipLayer(_Shown base, List<_Shown> clipped, List<_Shown> shown) {
    const full = AeChannel.still([100]);
    final (baseRow, _) = base;
    final (:standing, :picture) = _clipBase(base, shown);
    final clippedRows = [for (final (row, _) in clipped) row];
    final maps = _mapsOf(clippedRows, shown);
    final lenders = _lendersTo(clipped, base: baseRow, shown: shown);
    final (:nulls, :order) = _nullsOf([
      for (final (row, _) in [...clipped, ...lenders]) row,
    ]);
    final laid = <LayerId, AeLayer>{
      for (final (row, lay) in lenders) row.id: lay(nulls).copyWith(
        enabled: false,
      ),
      for (final (row, lay) in clipped) row.id: lay(nulls),
      baseRow.id: AeLayer(
        name: '${baseRow.name} stencil',
        source: picture,
        transform: _whole(opacity: full),
        stencils: true,
      ),
    };
    return AeLayer(
      name: baseRow.name,
      source: AeCompSource(
        _part(
          '${baseRow.name} clipping',
          (
            layers: [
              ...order,
              ...maps.values,
              AeLayer(
                name: baseRow.name,
                source: picture,
                transform: _whole(opacity: full),
                effects: const [aeWholeAlpha],
              ),
              ...laid.values,
            ],
            mattes: _mattesOf(clippedRows, laid),
            maps: maps,
          ),
        ),
      ),
      blend: standing.blend,
      enabled: standing.enabled,
      guide: standing.guide,
      transform: _whole(opacity: standing.transform?.opacity ?? full),
    );
  }

  /// A clipping group's [base]: its layer as it would stand by itself, and
  /// its picture painting normal at full strength — a comp of its own,
  /// which the group lays twice.
  ///
  /// ⚠️So it is made whole AFTER it is posed, as the app makes it: an
  /// effect runs before its layer's transform, and a posed layer made whole
  /// would mix the nothing round the drawing into its edge as it is read
  /// between pixels.
  ({AeLayer standing, AeCompSource picture}) _clipBase(
    _Shown base,
    List<_Shown> shown,
  ) {
    final (row, lay) = base;
    final (:nulls, :order) = _nullsOf([row]);
    final standing = lay(nulls);
    final painted = standing.copyWith(
      transform: standing.transform?.copyWith(
        opacity: const AeChannel.still([100]),
      ),
      blend: LayerBlendMode.normal,
      enabled: true,
      guide: false,
    );
    final maps = _mapsOf([row], shown);
    return (
      standing: standing,
      picture: AeCompSource(
        _part('${row.name} base', (
          layers: [...order, ...maps.values, painted],
          mattes: const [],
          maps: maps,
        )),
      ),
    );
  }

  /// The rows of [shown] that lend the rows [clipped] to [base] their shape
  /// ([trackMatteOf]) and are not of the group.
  List<_Shown> _lendersTo(
    List<_Shown> clipped, {
    required Layer base,
    required List<_Shown> shown,
  }) {
    final lent = {
      for (final (row, _) in clipped) ?trackMatteOf(cut.layers, row)?.row,
    }.difference({base.id, for (final (row, _) in clipped) row.id});
    return [
      for (final entry in shown)
        if (lent.contains(entry.$1.id)) entry,
    ];
  }

  /// A part of the cut as a comp of the canvas's size, in the script's
  /// ([comps]) before the comp it is laid in.
  AeComp _part(String name, _Stack stack) {
    final comp = AeComp(
      name: name,
      width: cut.canvasSize.width,
      height: cut.canvasSize.height,
      frames: frames,
      tucked: true,
      layers: stack.layers,
      mattes: stack.mattes,
      maps: stack.maps,
    );
    comps.add(comp);
    return comp;
  }

  /// A layer of the canvas's size where it stands, unmoved, at [opacity].
  AeTransform _whole({required AeChannel opacity}) {
    final canvas = cut.canvasSize;
    final middle = [canvas.width / 2, canvas.height / 2];
    return AeTransform(
      anchor: AeChannel.still(middle),
      position: AeChannel.still(middle),
      scale: const AeChannel.still([100, 100]),
      rotation: const AeChannel.still([0]),
      opacity: opacity,
    );
  }

  /// A folder that passes its rows through: a null carrying its transform.
  AeLayer _nullOf(Layer folder, Map<LayerId, AeLayer> nulls) => AeLayer(
    name: folder.name,
    source: const AeNullSource(),
    parent: nulls[folder.folderId],
    transform: _transformOf(folder, opacity: (_) => 1),
  );

  /// A folder that is a picture of its own: its comp, at its transform,
  /// strength and blend.
  AeLayer _folderLayer(
    Layer folder,
    AeComp comp,
    Map<LayerId, AeLayer> nulls,
  ) => AeLayer(
    name: folder.name,
    source: AeCompSource(comp),
    parent: nulls[folder.folderId],
    blend: folder.blendMode,
    enabled: _onInItsComp(folder),
    transform: _transformOf(
      folder,
      opacity: (frame) =>
          resolveFolderOpacityAt(folder: folder, frameIndex: frame),
    ),
    masks: _masksOf(folder.effects, blocks: folder.fxBlocks),
    effects: [
      ..._effectsOf(folder, folder.effects, blocks: folder.fxBlocks),
      ..._colorOf(folder),
    ],
  );

  /// A row's cels: its cel comp a frame at a time where [holds] says.
  ///
  /// ⚠️Laid at the ANIMATED opacity alone: the static one is in each cel's
  /// picture, each row of the cel at its own (`renderCelGroup`). ↩️Both were
  /// laid here from 2026-10-30 — a 50% row came out of After Effects at 25%
  /// (관제 2026-12-20, its pixels beside the app's, card ae-script-export ⑤).
  AeLayer _celLayer(
    Layer row,
    _Bank bank,
    List<({int frame, int source})> holds,
    Map<LayerId, AeLayer> nulls,
  ) {
    final carrier = fxCarrierOf(row, cut.layers) ?? row;
    final chain = chainWornBy(cut, row);
    return AeLayer(
      name: row.name,
      source: AeCompSource(bank.comp),
      timeRemap: holds,
      parent: nulls[row.folderId],
      blend: row.blendMode,
      enabled: _onInItsComp(row),
      // A direction is seen over the shot, never in it (Q3).
      guide: exportCelKindOf(row, cut.layers) == ExportCelKind.direction,
      transform: _transformOf(
        carrier,
        opacity: (frame) => resolveAnimatedOpacityAt(carrier, frame),
      ),
      masks: _masksOf(chain, blocks: carrier.fxBlocks),
      effects: [
        ..._effectsOf(row, chain, blocks: carrier.fxBlocks),
        ..._colorOf(row),
      ],
    );
  }

  /// The colour [row] shows in, after its chain — nothing for one that
  /// shows as drawn.
  static List<AeEffect> _colorOf(Layer row) =>
      switch (layerColorShownBy(row)) {
        final color? => aeLayerColorOf(color),
        null => const [],
      };

  /// An adjustment row: its effects over every layer under it in the comp,
  /// at its strength — their mix.
  AeLayer _adjustmentLayer(Layer row) => AeLayer(
    name: row.name,
    source: const AeAdjustmentSource(),
    enabled: _onInItsComp(row),
    transform: _whole(
      opacity: AeChannel.still([(row.opacity * 100).clamp(0.0, 100.0)]),
    ),
    masks: _masksOf(row.effects, blocks: row.fxBlocks),
    effects: _effectsOf(row, row.effects, blocks: row.fxBlocks),
  );

  /// The masks drawn in [chain] as After Effects' ([aeMaskOf]), each read
  /// where its basis says over [blocks], its owner's.
  List<AeMask> _masksOf(
    List<LayerEffect> chain, {
    required SplayTreeMap<int, TimelineExposure>? blocks,
  }) => [
    for (final effect in chain)
      if (effect.drawn != null)
        aeMaskOf(
          effect,
          frames: frames,
          paper: cut.canvasSize,
          blocks: blocks,
        ),
  ];

  /// [chain], [wearer]'s, as After Effects' nearest effects (Q5) — the ones
  /// it has, each read where its basis says over [blocks], its owner's; one
  /// it has none of, on, puts [wearer] in [leftOut]. Its masks are the
  /// layer's own ([_masksOf]), and it has no folders to hold any.
  List<AeEffect> _effectsOf(
    Layer wearer,
    List<LayerEffect> chain, {
    required SplayTreeMap<int, TimelineExposure>? blocks,
  }) {
    final carried = <AeEffect>[];
    for (final effect in effectsAsTheyAct(chain)) {
      final kin = aeEffectOf(
        effect,
        comp: (frames: frames, rate: rate),
        paper: cut.canvasSize,
        blocks: blocks,
      );
      if (kin != null) {
        carried.add(kin);
      } else if (effect.enabled && effect.kind != EffectKind.mask) {
        leftOut.add((row: wearer.name, what: AeLeftOut.effect));
      }
    }
    return carried;
  }

  /// [carrier]'s own transform over the comp, at [opacity] (0–1) a frame.
  AeTransform _transformOf(
    Layer carrier, {
    required double Function(int frame) opacity,
  }) {
    final canvas = cut.canvasSize;
    final samples = [
      for (var frame = 0; frame < frames; frame += 1)
        layerOwnPlacementAt(
          carrier: carrier,
          space: canvas,
          frameIndex: frame,
        ),
    ];
    return AeTransform(
      anchor: AeChannel.sampled(frames, (frame) {
        final anchor = samples[frame]?.anchorPoint;
        return [anchor?.x ?? canvas.width / 2, anchor?.y ?? canvas.height / 2];
      }),
      position: AeChannel.sampled(frames, (frame) {
        final center = samples[frame]?.pose.center;
        return [center?.x ?? canvas.width / 2, center?.y ?? canvas.height / 2];
      }),
      scale: AeChannel.sampled(frames, (frame) {
        final pose = samples[frame]?.pose;
        return [(pose?.scaleX ?? 1) * 100, (pose?.scaleY ?? 1) * 100];
      }),
      rotation: AeChannel.sampled(
        frames,
        (frame) => [samples[frame]?.pose.rotationDegrees ?? 0],
      ),
      opacity: AeChannel.sampled(
        frames,
        (frame) => [(opacity(frame) * 100).clamp(0.0, 100.0)],
      ),
    );
  }

  /// Which cel of its [bank] [row] shows where: a hold at every frame that
  /// changes, the cel comp's last, empty frame where it shows none of them.
  /// Null when none ever shows in the comp.
  List<({int frame, int source})>? _holdsOf(Layer row, _Bank bank) {
    final axis = cut.layers.byId(bank.axis);
    if (axis == null) {
      return null;
    }
    final shown = attachedRowAsShown(row, cut.layers).timeline;
    final blank = bank.comp.frames - 1;
    final holds = <({int frame, int source})>[];
    for (var frame = 0; frame < frames; frame += 1) {
      final source = bank.off.contains(exposedFrameIdAt(axis.timeline, frame))
          ? blank
          : bank.frameOf[exposedFrameIdAt(shown, frame)] ?? blank;
      if (holds.isEmpty || holds.last.source != source) {
        holds.add((frame: frame, source: source));
      }
    }
    return holds.any((each) => each.source != blank) ? holds : null;
  }
}
