import '../../core/on_a_worker.dart';
import '../brush_import_result.dart';
import '../brush_preset_id_mint.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:sqlite3/sqlite3.dart';

import '../../models/brush_anti_alias.dart';
import '../../models/brush_blend_mode.dart';
import '../../models/brush_correction.dart';
import '../../models/brush_flow_by_spacing.dart';
import '../../models/brush_in_and_out.dart';
import '../../models/separable_blend_mode.dart';
import '../../models/brush_input_source.dart';
import '../../models/brush_preset.dart';
import '../../models/brush_paper_levels.dart';
import '../../models/brush_pressure_curve.dart';
import '../../models/brush_settings.dart';
import '../../models/brush_shape.dart';
import '../../models/brush_texture_mode.dart';
import '../../models/brush_tip_falloff.dart';
import '../../models/brush_tip_mask.dart';
import '../../models/brush_tip_rotation_mode.dart';
import '../../models/brush_tip_order.dart';
import '../../models/import/import_warning.dart';
import '../brush_tip_coverage.dart';
import '../brush_tip_image_codec.dart';
import '../persistence/sqlite_bytes.dart';
import 'sut_material_tip.dart';

/// Thrown when the file cannot be read as a Clip Studio brush at all.
class SutDecodeException extends ImportRefusal {
  const SutDecodeException(super.reason);
}

/// Decodes a Clip Studio Paint brush file — a SQLite database holding tool
/// nodes (`Node`), their parameters (`Variant`), and, when the brush was
/// exported with its materials, embedded tip bitmaps (`MaterialFile`).
///
/// Mapping (verified against real CSP 1.x/3.x exports): `BrushSize` px when
/// `BrushSizeUnit` is 0 (other units warn rather than mis-scale),
/// `Opacity`/`BrushFlow`/`BrushHardness`/`BrushThickness` percent,
/// `BrushInterval` percent -> spacing ratio ([_spacingOf]), `BrushRotation`
/// degrees clockwise ([_placementOf]),
/// `*Effector` values carry the input-source flags (0x10 pen pressure,
/// 0x80 random -> the jitters). The dual tip rides `UseDualBrush` +
/// `DualPatternImageArray`. Tip bitmaps live in `MaterialFile.FileData` (a CSP
/// material archive — [sutMaterialTipCoverage]), joined through the UTF-16
/// catalog path in `BrushPatternImageArray`. The Variant schema varies across
/// CSP versions,
/// so every column read tolerates absence.
///
/// ⚠️The rows are read on a worker, as a `.psd` is
/// (`psd_expand_import.dart`): [readSqliteBytes] copies the whole file out
/// synchronously, and the materials are read whole — on the UI isolate a
/// large brush file would stop the app for both (board
/// `three-readers-copy-an-sqlite-file-their-own-way`). The tips decode here,
/// where the engine is.
Future<BrushImportResult> decodeSutBrushFile(
  Uint8List bytes, {
  required String sourceName,
}) async {
  final _SutRows rows;
  try {
    rows = await onAnIsolateOfItsOwn(() => readSqliteBytes(bytes, _rowsOf));
  } on SqliteException catch (error) {
    throw SutDecodeException(
      ImportWarning(
        'sutUnreadable',
        'This file is not a readable Clip Studio brush ({error}).',
        {'error': error.message},
      ),
    );
  }
  return _decode(rows, sourceName: sourceName);
}

/// What a brush file's database holds, out of it: plain values, for the
/// worker to hand across.
typedef _SutRows = ({
  Map<int, Map<String, Object?>> variantsById,
  List<({String path, Uint8List data})> materials,
  List<Map<String, Object?>> nodes,
});

_SutRows _rowsOf(Database database) {
  final tables = database
      .select("SELECT name FROM sqlite_master WHERE type='table'")
      .map((row) => row['name'] as String)
      .toSet();
  if (!tables.contains('Node') || !tables.contains('Variant')) {
    throw const SutDecodeException(
      ImportWarning(
        'sutNoBrushData',
        'No Clip Studio brush data found in this file.',
      ),
    );
  }

  final variantsById = <int, Map<String, Object?>>{};
  for (final row in database.select('SELECT * FROM Variant')) {
    final id = row['VariantID'];
    if (id is int) {
      variantsById[id] = Map<String, Object?>.from(row);
    }
  }

  final materials = <({String path, Uint8List data})>[];
  if (tables.contains('MaterialFile')) {
    for (final row in database.select('SELECT * FROM MaterialFile')) {
      final data = row['FileData'];
      // An EMPTY catalog path falls back too, not only a missing one: the
      // user's 색연필 (F-456) stores '' there and names its tip by the
      // original path — read as absent, its tip came in as a plain circle.
      final catalog = row['CatalogPath'];
      final catalogPath = catalog is String && catalog.isNotEmpty
          ? catalog
          : row['OriginalPath'];
      if (data is Uint8List &&
          catalogPath is String &&
          catalogPath.isNotEmpty) {
        materials.add((path: _stripLayerSuffix(catalogPath), data: data));
      }
    }
  }

  return (
    variantsById: variantsById,
    materials: materials,
    nodes: [
      for (final row in database.select('SELECT * FROM Node'))
        Map<String, Object?>.from(row),
    ],
  );
}

Future<BrushImportResult> _decode(
  _SutRows rows, {
  required String sourceName,
}) async {
  final (:variantsById, :materials, :nodes) = rows;
  final warnings = <String>[];
  final mint = BrushPresetIdMint();

  final presets = <BrushPreset>[];
  var nodeIndex = 0;
  for (final node in nodes) {
    nodeIndex += 1;
    final variantId = node['NodeVariantID'];
    final variant = variantId is int ? variantsById[variantId] : null;
    // Group/root nodes have no usable parameter set.
    if (variant == null || variant['BrushSize'] == null) {
      continue;
    }

    final nodeName = node['NodeName'];
    final name = nodeName is String && nodeName.isNotEmpty
        ? nodeName
        : '$sourceName brush $nodeIndex';
    final uuid = node['NodeUuid'];
    final idBase = uuid is Uint8List && uuid.length >= 16
        ? 'sut-${_hex(uuid)}'
        : 'sut-$sourceName-$nodeIndex';
    final presetId = mint.next(idBase);

    var tips = const <BrushTipMask>[];
    if (_intOf(variant['BrushUsePatternImage']) == 1) {
      final turned = Map<BrushTipMask, BrushTipMask>.identity();
      tips = [
        for (final (:mask, drawn: _) in await _picturesOfArray(
          variant['BrushPatternImageArray'],
          materials: materials,
          maskId: '$idBase-tip',
          part: (brushName: name, describe: 'tip bitmap', warnings: warnings),
        ))
          if (_squeezedAcross(variant, 'Brush'))
            turned[mask] ??= mask.turnedAQuarter
          else
            mask,
      ];
    }
    // Paper texture material (canvas-anchored overlay), referenced the same
    // way as the pattern array.
    BrushTipMask? textureMask;
    var textureScale = 1.0;
    var textureInvert = false;
    var textureBrightness = 0.0;
    var textureContrast = 0.0;
    var textureMode = BrushTextureMode.multiply;
    if (variant['TextureImage'] != null) {
      final part = (
        brushName: name,
        describe: 'paper texture',
        warnings: warnings,
      );
      final paper = _theOneOf(
        await _picturesOfArray(
          variant['TextureImage'],
          materials: materials,
          maskId: '$idBase-texture',
          part: part,
        ),
        part,
      );
      if (paper != null) {
        textureMask = paper.mask;
        // `TextureScale2` is a percentage of the texture's native size.
        textureScale = brushPaperScale(
          _doubleOf(variant['TextureScale2']),
          drawn: paper.drawn,
          kept: paper.mask,
        );
        // ⛔CARRIED, not baked in here — see the same change in the ABR
        // importer. The levels are three brush settings now, so baking them
        // into the mask on the way in would be the one thing that could
        // make them unreachable.
        //
        // 濃度反転 — the same switch the Photoshop importer honours as
        // `InvT`, and it was going unread on this side.
        textureInvert = _intOf(variant['TextureReverseDensity']) == 1;
        textureBrightness = _signedPercent(variant['TextureBrightness']);
        textureContrast = _signedPercent(variant['TextureContrast']);
        textureMode = _textureModeOf(
          variant['TextureCompositeMode'],
          brushName: name,
          warnings: warnings,
        );
        // Rotation stays unmapped on purpose: the tiled samplers run off a
        // separable per-axis lattice that exists precisely BECAUSE textures
        // never rotate, so honouring one brush's angle would cost every
        // textured brush its fast path.
        final rotation = _doubleOf(variant['TextureRotate']) ?? 0.0;
        if (rotation != 0.0) {
          warnings.add(
            'Brush "$name": paper texture rotation '
            '(${rotation.round()}°) is not applied.',
          );
        }
      }
    }
    // Dual brush: a second tip whose coverage multiplies the primary's,
    // referenced through its own pattern array.
    //
    // 📏A DUAL TIP AT 通常 COMES IN WITHOUT IT (유저 2026-10-25, board
    // an-imported-pencil-drops-its-second-brush Q2 「「通常」과 두 번째 종이
    // 결까지 맞춘다」): the user drew 鉛筆 in Clip Studio with its dual tip at
    // 通常 and with it off, and the two lines measure alike — 3.64 and 3.60
    // ink a column, the same width, the same grain. At 乗算 the line drew
    // nothing. ↩️It came in as multiply — a mask that thinned every line
    // the pencil drew. ⚠️One brush measured; what 通常 does with a second
    // tip wider than the first is not.
    BrushTipMask? dualMask;
    final dualAtNormal =
        _intOf(variant['UseDualBrush']) == 1 &&
        _intOf(variant['DualBrushCompositeMode']) == 0;
    if (dualAtNormal) {
      warnings.add(
        'Brush "$name": dual brush tip at 通常 draws as no dual tip; '
        'imported without it.',
      );
    }
    if (!dualAtNormal &&
        _intOf(variant['UseDualBrush']) == 1 &&
        _intOf(variant['DualUsePatternImage']) == 1) {
      final part = (
        brushName: name,
        describe: 'dual brush tip',
        warnings: warnings,
      );
      dualMask = _theOneOf(
        await _picturesOfArray(
          variant['DualPatternImageArray'],
          materials: materials,
          maskId: '$idBase-dual',
          part: part,
        ),
        part,
      )?.mask;
      if (_squeezedAcross(variant, 'Dual')) {
        dualMask = dualMask?.turnedAQuarter;
      }
    }

    final unread = _asksForMore(variant, dual: dualMask != null);
    if (unread.isNotEmpty) {
      warnings.add(
        'Brush "$name": uses ${unread.join(', ')}, which this app does not '
        'have; imported without.',
      );
    }

    presets.add(
      BrushPreset(
        id: presetId,
        name: name,
        settings: _settingsFromVariant(
          variant,
          tips: tips,
          textureMaskSource: textureMask,
          textureScale: textureScale,
          textureInvert: textureInvert,
          textureBrightness: textureBrightness,
          textureContrast: textureContrast,
          textureMode: textureMode,
          dualMask: dualMask,
          brushName: name,
          warnings: warnings,
        ),
      ),
    );
  }

  return BrushImportResult.orRefused(
    presets,
    warnings,
    refusal: SutDecodeException.new,
  );
}

/// What the brush has on that changes its picture and nothing here reads, by
/// Clip Studio's names: a brush that draws another picture for it says so as
/// it comes in (관제 2026-12-31, card
/// every-column-of-a-clip-studio-brush-is-measured-or-guessed). What its
/// second tip — in, where [dual] says — asks for is named as that tip's.
List<String> _asksForMore(
  Map<String, Object?> variant, {
  required bool dual,
}) {
  bool on(String column) => (_intOf(variant[column]) ?? 0) != 0;
  return [
    if (on('BrushUseWaterEdge')) '水彩境界',
    if (on('BrushRibbon')) 'リボン',
    if (on('BrushContinuousPlot')) '連続吹き付け',
    if (on('BrushChangePatternColor')) 'ブラシ先端の色の変化',
    if (on('BrushChangeStrokeColor')) 'ストロークの色の変化',
    if (on('BrushPatternReverseHorizontal') ||
        on('BrushPatternReverseVertical'))
      'ブラシ先端の反転',
    // 🔬Of 下地混色's three ways (0 色混ぜ · 1 にじみ · 2 色重ね) the second
    // lays a stroke far fainter than the first and soft at its edge, the
    // third nearly as the first does; 混色モード 0 is 通常.
    if (on('BrushUseWaterColor') && _intOf(variant['BrushWaterColor']) == 1)
      'にじみ',
    if (on('BrushUseWaterColor') && on('BrushColorMixingMode')) '混色モード',
    // 🔬How far a spray throws goes by the brush's size, each particle as
    // large as ever; here it goes with the particle's.
    if (on('BrushUseSpray') &&
        !mapEquals(
          _effectorCurves(variant['BrushSizeEffector']),
          _effectorCurves(variant['BrushSpraySizeEffector']),
        ))
      '散布の広がりの影響元',
    if (on('BrushUseSpray') && on('BrushSprayUseFixedPoint')) '散布の固定位置',
    if (on('BrushUseSpray') &&
        (_effectorFlags(variant['BrushRotationEffectorInSpray']) ?? 0) &
                0x200 !=
            0)
      '散布中心に集中',
    if (dual && variant['DualTextureImage'] != null) '2番目のブラシの紙質',
    if (dual && on('DualRibbon')) '2番目のブラシのリボン',
  ];
}

BrushSettings _settingsFromVariant(
  Map<String, Object?> variant, {
  required List<BrushTipMask> tips,
  required String brushName,
  required List<String> warnings,
  BrushTipMask? textureMaskSource,
  bool textureInvert = false,
  double textureBrightness = 0.0,
  double textureContrast = 0.0,
  BrushTextureMode textureMode = BrushTextureMode.multiply,
  double textureScale = 1.0,
  BrushTipMask? dualMask,
}) {
  final sizeUnit = _intOf(variant['BrushSizeUnit']) ?? 0;
  final brushSize = _pixelsOf(variant, 'BrushSize') ?? 24.0;
  if (sizeUnit != 0 && sizeUnit != 2) {
    warnings.add(
      'Brush "$brushName": size is stored in an unrecognised unit '
      '(BrushSizeUnit $sizeUnit); imported as $brushSize px, which may not '
      'match Clip Studio.',
    );
  }
  final opacityPercent = _doubleOf(variant['Opacity']) ?? 100.0;
  final flowPercent = _doubleOf(variant['BrushFlow']) ?? 100.0;
  final hardnessPercent = _doubleOf(variant['BrushHardness']) ?? 100.0;
  final placement = _placementOf(variant, 'Brush', size: brushSize);

  // BB-3: effectors map to response CURVES — each source's 最小値 is its
  // curve's own minimum. Opacity and flow effectors import as their own
  // channels (they used to be OR-merged into one opacity bool).
  // ⛔EVERY enabled source, not just pressure. A Clip Studio brush can drive
  // one setting from several inputs at once, each with its own curve;
  // reading only the first one imported a tilt brush as a plain one.
  // ★Thickness IS roundness here and Interval IS spacing, so their effectors
  // land on those settings' rows (F-176-Q2) — ランダム included, which is what
  // stops a textured stamp brush looking stamped and breaks up the even beat
  // of its dabs. MixColor and MixAlpha are 絵の具量 and 絵の具濃度, as the
  // knobs below read them (gouache card Q9 = a).
  // ⚠️A spray's stamp has its size's inputs in a column of its own, and what
  // ブラシサイズの影響元 does to the spread is not read, and said so
  // ([_asksForMore]): here the spread goes with the stamp (card
  // an-imported-spray-brush-throws-its-whole-size).
  final sizeEffector = _sprays(variant, 'Brush')
      ? 'BrushSpraySizeEffector'
      : 'BrushSizeEffector';
  final curves = <BrushDynamicsKey, BrushPressureCurve>{
    for (final (target, column) in [
      (BrushPressureTarget.size, sizeEffector),
      (BrushPressureTarget.opacity, 'BrushOpacityEffector'),
      (BrushPressureTarget.flow, 'BrushFlowEffector'),
      (BrushPressureTarget.roundness, 'BrushThicknessEffector'),
      (BrushPressureTarget.spacing, 'BrushIntervalEffector'),
      (BrushPressureTarget.paintAmount, 'BrushMixColorEffector'),
      (BrushPressureTarget.paintDensity, 'BrushMixAlphaEffector'),
      // テクスチャ濃度's 影響元 (the row F-456's pencils press into the tooth
      // with). ↩️Unread: 鉛筆R's pressed grain came in as a fixed density
      // (brush-readers-drop-settings-the-app-has, 12-12).
      (BrushPressureTarget.textureDensity, 'TextureDensityEffector'),
    ])
      for (final entry in _effectorCurves(variant[column]).entries)
        (target, entry.key): entry.value,
  };

  // Ground-colour mixing (밑바탕 혼색). `BrushUseWaterColor` is the gate and
  // it matters: brushes that never enabled mixing still carry stored knob
  // values (鉛筆R sits at 물감량 50 with the gate off). The three knobs are
  // percentages; 불투명 수채 reading 색 늘이기 0 while the wet brushes read
  // 10-50 is the tell that this column is the smear, not the pickup.
  final mixesGroundColor = _intOf(variant['BrushUseWaterColor']) == 1;
  final paintAmount = _percentRatio(variant['BrushMixColor'], fallback: 1.0);
  final paintDensity = _percentRatio(variant['BrushMixAlpha'], fallback: 1.0);
  final colorStretch = _percentRatio(
    variant['BrushMixColorExtension'],
    fallback: 0.0,
  );

  final settings = BrushSettings(
    size: placement.size,
    opacity: (opacityPercent / 100.0).clamp(0.0, 1.0).toDouble(),
    flow: (flowPercent / 100.0).clamp(0.0, 1.0).toDouble(),
    hardness: (hardnessPercent / 100.0).clamp(0.0, 1.0).toDouble(),
    falloff: BrushTipFalloff.soft,
    spacing: placement.spacing,
    roundness: placement.roundness,
    angleDegrees: placement.angleDegrees,
    curves: curves,
    tips: tips,
    tipOrder: _tipOrderOf(variant, brushName: brushName, warnings: warnings),
    rotationMode: placement.rotationMode,
    angleJitter: placement.angleJitter,
    scatterRadiusRatio: placement.scatterRadiusRatio,
    scatterCount: placement.scatterCount,
    scatterBias: placement.scatterBias,
    dualMask: dualMask,
    // ✏️`DualBrushCompositeMode` READS NOW (v33). It was the next thing that
    // brush wanted and it wanted an engine field; the field exists.
    //
    // ⛔It is the SAME 合成モード menu index the main tip's `CompositeMode`
    // uses, so it goes through the same [_blendModeOf] — a second table
    // would be a second chance to get 加算 wrong. Narrowed to the separable
    // half afterwards: a dual tip combines two COVERAGES, and 背景/消去
    // answer a question about pixels and alpha that a mask pair does not
    // ask (a tip at 通常 never gets here — the decode leaves it out).
    // ウェット水彩 stores 12, which is 加算.
    dualCompositeMode: dualMask == null
        ? SeparableBlendMode.multiply
        : _dualCompositeModeOf(
            variant['DualBrushCompositeMode'],
            brushName: brushName,
            warnings: warnings,
          ),
    textureMaskSource: textureMaskSource,
    textureInvert: textureInvert,
    textureBrightness: textureBrightness,
    textureContrast: textureContrast,
    // 濃度強調.
    textureLevels: _intOf(variant['TextureStressDensity']) == 1
        ? BrushPaperLevels.stressed
        : BrushPaperLevels.shifted,
    textureMode: textureMode,
    // 描点ごとに適用, off unless the file says it is on.
    textureOnStroke:
        textureMaskSource != null && _intOf(variant['TextureForPlot']) != 1,
    textureScale: textureScale,
    textureDensity: _textureDensityOf(variant),
    mixesGroundColor: mixesGroundColor,
    paintAmount: paintAmount,
    paintDensity: paintDensity,
    colorStretch: colorStretch,
    flowBySpacing: _flowBySpacingOf(variant, 'Brush'),
    // ブラシ先端同士を比較暗で合成.
    keepsDarkestDab: _intOf(variant['BrushBlendPatternByDarken']) == 1,
    // Its stamps a pixel apart at the least ([BrushShape.leastStampGap]).
    leastGap: 1,
    blendMode: _blendModeOf(
      variant['CompositeMode'],
      brushName: brushName,
      warnings: warnings,
    ),
    antiAlias: _antiAliasOf(
      variant['AntiAlias'],
      brushName: brushName,
      warnings: warnings,
    ),
    correction: _correctionOf(variant),
    inAndOut: _inAndOutOf(variant, brushName: brushName, warnings: warnings),
  );
  // The second tip's own way along the path, read by the first tip's
  // reader under its `Dual` prefix — once a tip arrived: inactive dual
  // settings keep their stored defaults (`DualSize` 30 sits on brushes that
  // never enabled a dual tip).
  if (dualMask == null) {
    return settings;
  }
  final second = _placementOf(
    variant,
    'Dual',
    size: _pixelsOf(variant, 'DualSize') ?? brushSize,
  );
  return settings.copyWith(
    dualMaskScale: (second.size / placement.size).clamp(0.05, 10.0).toDouble(),
    dualSpacing: second.spacing,
    dualRoundness: second.roundness,
    dualAngleDegrees: second.angleDegrees,
    dualRotationMode: second.rotationMode,
    dualAngleJitter: second.angleJitter,
    dualScatterRadiusRatio: second.scatterRadiusRatio,
    dualScatterCount: second.scatterCount,
    dualScatterBias: second.scatterBias,
    // 🔬One stamp of it at 30 lays 76 of 255, thinned by how close they lie
    // as the first tip's (검증/메인PC 2026-12-31, card
    // every-column-of-a-clip-studio-brush-is-measured-or-guessed). ↩️It was
    // how hard the whole second stroke bit (`dualDensity`), however its
    // stamps piled up.
    dualFlow: _percentRatio(variant['DualFlow'], fallback: 1.0),
    dualFlowBySpacing: _flowBySpacingOf(variant, 'Dual'),
    dualKeepsDarkestDab:
        _intOf(
          variant['DualBlendPatternByDarken2'] ??
              variant['DualBlendPatternByDarken'],
        ) ==
        1,
  );
}

/// The brush's 補正, every column of it the user's five files carry
/// (F-418): its 手ブレ補正 (`FlickerReduction`, Clip Studio's 0..100) on
/// our scale, the speed's say in it, the 後補正 and the corners.
///
/// 🗣️A file without the 手ブレ補正 reads as Clip Studio's 0 (유저
/// 2026-10-20, F-418-Q6: 「없으면 클튜 0인거랑 동일한 우리의 값으로
/// 기본값으로」). A 後補正 that is off is 0 whatever strength it keeps
/// ([BrushCorrection.postStrength]); a part the file leaves out keeps our
/// default.
BrushCorrection _correctionOf(Map<String, Object?> variant) {
  const fallback = BrushCorrection();
  double finite(String column, double otherwise) {
    final value = _doubleOf(variant[column]);
    return value == null || !value.isFinite ? otherwise : value;
  }

  bool flag(String column, bool otherwise) => switch (_intOf(
    variant[column],
  )) {
    null => otherwise,
    final value => value != 0,
  };
  return BrushCorrection(
    sharpenCorners: flag('BrushSharpenCorner', fallback.sharpenCorners),
    stabilization: finite(
      'FlickerReduction',
      0,
    ).clamp(0.0, BrushCorrection.maxStabilization),
    steadyingBySpeed: BrushSteadyingBySpeed.fromClipStudio(
      bySpeed: _intOf(variant['FlickerReductionBySpeed']),
      type: _intOf(variant['FlickerReductionBySpeedType']),
    ),
    postStrength: flag('BrushUseRevision', false)
        ? finite('BrushRevision', 0).clamp(0.0, BrushCorrection.maxPostStrength)
        : 0,
    postBySpeed: flag('BrushRevisionBySpeed', fallback.postBySpeed),
    postByViewScale: flag('BrushRevisionByViewScale', fallback.postByViewScale),
    postBezier: flag('BrushRevisionBezier', fallback.postBezier),
  );
}

/// The brush's 入り抜き (brush-in-and-out): how far its 入り and its 抜き
/// run, and what they leave of the size and of the 濃度 — `BrushFlow`, our
/// flow.
///
/// 📏Read off the user's four brushes (2026-11-03): `BrushUseIn` and
/// `BrushUseOut` say whether each is on, `BrushInLength` and
/// `BrushOutLength` how far, their unit columns 0 and `BrushInOutType` 0 on
/// every one — 長さ指定, the one way we lay it (brush-in-and-out-Q1).
/// `BrushInOutTarget` says what it reaches ([_inAndOutReach]).
///
/// A brush set another way — パーセント指定, フェード, a length in another
/// unit — comes in without it, and says so, rather than at a wrong scale.
BrushInAndOut _inAndOutOf(
  Map<String, Object?> variant, {
  required String brushName,
  required List<String> warnings,
}) {
  final comesIn = _intOf(variant['BrushUseIn']) == 1;
  final goesOut = _intOf(variant['BrushUseOut']) == 1;
  if (!comesIn && !goesOut) {
    return BrushInAndOut.none;
  }
  final type = _intOf(variant['BrushInOutType']) ?? 0;
  final inUnit = _intOf(variant['BrushInLengthUnit']) ?? 0;
  final outUnit = _intOf(variant['BrushOutLengthUnit']) ?? 0;
  if (type != 0 || inUnit != 0 || outUnit != 0) {
    warnings.add(
      'Brush "$brushName": its start and end are set in a way this app does '
      'not lay (BrushInOutType $type, units $inUnit/$outUnit); imported '
      'without them.',
    );
    return BrushInAndOut.none;
  }
  final reach = _inAndOutReach(variant['BrushInOutTarget']);
  final unread = reach.keys.where(
    (id) => id != _inAndOutSize && id != _inAndOutFlow,
  );
  if (unread.isNotEmpty) {
    warnings.add(
      'Brush "$brushName": its start and end also reach settings this app '
      'does not taper (Clip Studio ids ${unread.join(', ')}); imported '
      'with the size and the flow only.',
    );
  }
  double length(String column) {
    final value = _doubleOf(variant[column]);
    return value == null || !value.isFinite
        ? 0
        : value.clamp(0.0, BrushInAndOut.maxLength).toDouble();
  }

  return BrushInAndOut(
    inLength: comesIn ? length('BrushInLength') : 0,
    outLength: goesOut ? length('BrushOutLength') : 0,
    sizeMinimum: reach[_inAndOutSize] ?? 1,
    flowMinimum: reach[_inAndOutFlow] ?? 1,
    rounded: true,
  );
}

/// Clip Studio's ids in `BrushInOutTarget` for ブラシサイズ and ブラシ濃度.
const _inAndOutSize = 1001;
const _inAndOutFlow = 1021;

/// The settings a `BrushInOutTarget` ticks, by Clip Studio's id, each with
/// what it leaves of that setting, 0..1.
///
/// 📏Three int32s (12, the count, 12), then three per setting it can reach:
/// the setting's id, whether it is ticked, its minimum — big-endian, as
/// the effectors are ([_effectorFlags]). Twenty-one on all four of the
/// user's brushes, the same ids in the same order.
///
/// 📏The ids and the whole percents of the minimum off a brush saved with one
/// of the two ticked at 30 (검증/메인PC 2026-12-31, card every-column-of-a-
/// clip-studio-brush-is-measured-or-guessed). ↩️They were read by their place
/// in the list, one along: 112 for ブラシサイズ, 1001 for ブラシ濃度, so a brush
/// that thinned came in fading. 50000 more is the second tip's.
Map<int, double> _inAndOutReach(Object? target) {
  if (target is! Uint8List || target.length < 12) {
    return const {};
  }
  final data = ByteData.sublistView(target);
  final end = 12 + data.getInt32(4) * 12;
  return {
    for (var at = 12; at < end && at + 12 <= target.length; at += 12)
      if (data.getInt32(at + 4) != 0)
        data.getInt32(at): (data.getInt32(at + 8) / 100)
            .clamp(0.0, 1.0)
            .toDouble(),
  };
}

/// How hard Clip Studio draws this brush's edge.
///
/// `AntiAlias` is the INDEX of the アンチエイリアス control, a row of four
/// buttons in the order なし・弱・中・強 — the same order and the same count
/// as [BrushAntiAlias]. Verified against four real brushes, one per level
/// (2026-09-09): G펜 3, 質感が残るように混ぜる 2, 鉛筆R 1, 水筆 0.
///
/// 🚨WHAT IS AND IS NOT VERIFIED. That the column exists, that it varies, and
/// that 3 is 強 are measured — G펜 ships from Clip Studio at 強 and stores 3.
/// Which of 1 and 2 is 弱 and which is 中 follows from the control's ORDER,
/// not from a reading, and the cheapest check is opening one file in Clip
/// Studio and looking at the panel. The two are adjacent steps of one ramp,
/// so a swap would be a subtle edge difference rather than a wrong brush.
///
/// ⛔Not `BrushAntiAlias.values[index]`: that would make Clip Studio's
/// encoding depend on our declaration order, so reordering the enum would
/// silently re-map every imported brush. The table says the mapping out loud.
///
/// ⚠️`DualAntiAlias` is a SEPARATE column for the dual tip and is not this.
/// Every one of the four files parks it at 2 while their own `AntiAlias`
/// spans 0..3, which is exactly the shape of a value nobody set.
BrushAntiAlias _antiAliasOf(
  Object? value, {
  required String brushName,
  required List<String> warnings,
}) {
  final index = _intOf(value);
  final mapped = switch (index) {
    0 => BrushAntiAlias.none, // なし
    1 => BrushAntiAlias.low, // 弱
    2 => BrushAntiAlias.medium, // 中
    3 => BrushAntiAlias.high, // 強
    _ => null,
  };
  if (mapped != null) {
    return mapped;
  }
  if (index != null) {
    warnings.add(
      'Brush "$brushName": anti-aliasing level $index is not one of Clip '
      'Studio\'s four; imported as 強.',
    );
  }
  // An absent column is an older file, and 強 is both Clip Studio's common
  // setting and our identity — the edge the engine already drew.
  return BrushAntiAlias.high;
}

/// The blend a Clip Studio sub tool composites with.
///
/// `CompositeMode` is the INDEX of Clip Studio's 合成モード menu, read off
/// the brush menu itself. Two entries had already been pinned by real files
/// — 0 通常 across nine brushes, 2 乗算 on ウェット水彩 — and the menu's order
/// puts 乗算 third, which is what confirmed the encoding rather than a
/// coincidence of two numbers.
///
/// Note the LAYER menu is a different, shorter list: it has no 消去, 背景,
/// 透明度置換 or the (黒)/(白) burn and dodge variants, so its indices do not
/// line up. This table is the brush menu's.
///
/// ⛔This used to answer "does this brush PIN a blend?", and index 0 meant
/// "no". It does not any more (유저 2026-09-08): a brush simply HAS a blend,
/// 通常 included, so 0 is a value like every other index and an unreadable
/// column falls back to it rather than to an absence.
BrushBlendMode _blendModeOf(
  Object? value, {
  required String brushName,
  required List<String> warnings,
}) {
  final mode = _intOf(value);
  if (mode == null || mode == 0) {
    return BrushBlendMode.color; // 通常
  }
  final mapped = switch (mode) {
    1 => BrushBlendMode.darken, // 比較(暗)
    2 => BrushBlendMode.multiply, // 乗算
    3 => BrushBlendMode.colorBurn, // 焼き込みカラー
    4 => BrushBlendMode.linearBurn, // 焼き込み(リニア)
    6 => BrushBlendMode.subtract, // 減算
    7 => BrushBlendMode.lighten, // 比較(明)
    8 => BrushBlendMode.screen, // スクリーン
    9 => BrushBlendMode.colorDodge, // 覆い焼きカラー
    10 => BrushBlendMode.glowDodge, // 覆い焼き(発光)
    12 => BrushBlendMode.add, // 加算
    13 => BrushBlendMode.glowAdd, // 加算(発光)
    14 => BrushBlendMode.overlay, // オーバーレイ
    15 => BrushBlendMode.softLight, // ソフトライト
    16 => BrushBlendMode.hardLight, // ハードライト
    17 => BrushBlendMode.difference, // 差の絶対値
    18 => BrushBlendMode.erase, // 消去
    19 => BrushBlendMode.behind, // 背景
    23 => BrushBlendMode.vividLight, // ビビッドライト
    24 => BrushBlendMode.linearLight, // リニアライト
    25 => BrushBlendMode.pinLight, // ピンライト
    26 => BrushBlendMode.hardMix, // ハードミックス
    27 => BrushBlendMode.exclusion, // 除外
    28 => BrushBlendMode.darkerColor, // カラー比較(暗)
    29 => BrushBlendMode.lighterColor, // カラー比較(明)
    30 => BrushBlendMode.divide, // 除算
    31 => BrushBlendMode.hue, // 色相
    32 => BrushBlendMode.saturation, // 彩度
    33 => BrushBlendMode.chroma, // カラー
    34 => BrushBlendMode.luminosity, // 輝度
    _ => null,
  };
  if (mapped != null) {
    return mapped;
  }
  // The rest of the menu exists, it just has no kernel on this engine yet.
  // Naming it beats a bare number: it says what a brush would need.
  warnings.add(
    'Brush "$brushName": blend mode ${_clipStudioBlendName(mode)} has no '
    'equivalent yet; imported as 通常.',
  );
  return BrushBlendMode.color;
}

/// The 合成モード menu entry at [index], for warnings.
String _clipStudioBlendName(int index) => switch (index) {
  5 => '焼き込み(黒)',
  11 => '覆い焼き(白)',
  20 => '透明度置換',
  21 => '比較(濃度)',
  22 => '消去(比較)',
  _ => '#$index',
};

/// How a Clip Studio sub tool lays its paper on its coverage.
///
/// `TextureCompositeMode` is the INDEX of its 紙質適用方法 menu, top to
/// bottom, read off the user's screenshots (brush-fidelity, 2026-11-01): 0
/// 通常, 1 乗算, 2 減算, 3 比較, 4 輪郭, 5 オーバーレイ, 6 覆い焼きカラー,
/// 7 焼き込みカラー, 8 ハードミックス, 9 高さ.
///
/// ↩️The column went unread: every paper came in as 乗算 and nothing said
/// so, though the reference brushes stand at 減算 and 輪郭. Read since
/// 11-01, the eight the engine did not draw still came in as 乗算, and 高さ
/// as this app's own height, till the ten were measured in Clip Studio
/// (12-20, card clip-studios-ten-paper-modes). A file without the column is
/// an older one: 乗算, as it drew.
///
/// ⛔SECOND: the Photoshop reader's `_textureModeOf` is the same law in its
/// own vocabulary (12-12). Two, so not merged (the rule of three) — a third
/// reader of a paper's mode makes them one.
BrushTextureMode _textureModeOf(
  Object? value, {
  required String brushName,
  required List<String> warnings,
}) {
  final index = _intOf(value);
  final mode = switch (index) {
    null => BrushTextureMode.multiply,
    0 => BrushTextureMode.normal,
    1 => BrushTextureMode.multiply,
    2 => BrushTextureMode.subtract,
    3 => BrushTextureMode.compare,
    4 => BrushTextureMode.outline,
    5 => BrushTextureMode.overlay,
    6 => BrushTextureMode.colorDodge,
    7 => BrushTextureMode.colorBurn,
    8 => BrushTextureMode.hardMix,
    9 => BrushTextureMode.clipHeight,
    _ => null,
  };
  if (mode == null) {
    warnings.add(
      'Brush "$brushName": paper texture at #$index has no equivalent yet; '
      'imported as 乗算.',
    );
  }
  return mode ?? BrushTextureMode.multiply;
}

/// Reads a -100..100 percentage column as a -1..1 ratio, 0 neutral.
///
/// Real files pin the neutral point: brushes that never touched their paper
/// controls store 0, not 100.
double _signedPercent(Object? value) {
  final percent = _doubleOf(value);
  if (percent == null || !percent.isFinite) {
    return 0.0;
  }
  return (percent / 100.0).clamp(-1.0, 1.0).toDouble();
}

/// Reads a 0-100 percentage column as a 0..1 ratio.
double _percentRatio(Object? value, {required double fallback}) {
  final percent = _doubleOf(value);
  if (percent == null || !percent.isFinite) {
    return fallback;
  }
  return (percent / 100.0).clamp(0.0, 1.0).toDouble();
}

/// A length the file stores in [column], in pixels, or null where it says
/// none that is one.
///
/// Its `Unit` column scales the stored number: 0 stores pixels outright, 2
/// stores tenths of one. Confirmed against Clip Studio itself — 小さな雲
/// stores 15 and reads 150, 水彩うろこ雲 stores 30 and reads 300, while
/// every unit-0 brush matches its stored number exactly.
double? _pixelsOf(Map<String, Object?> variant, String column) {
  final stored = _doubleOf(variant[column]);
  if (stored == null || !stored.isFinite || stored <= 0) {
    return null;
  }
  return _intOf(variant['${column}Unit']) == 2 ? stored * 10.0 : stored;
}

/// 間隔に応じて濃度を調節 of the tip under [prefix]. A column an older file
/// leaves out says nothing, and is read as a new brush has it: on.
BrushFlowBySpacing _flowBySpacingOf(
  Map<String, Object?> variant,
  String prefix,
) => switch (_intOf(variant['${prefix}AdjustFlowByInterval'])) {
  0 => BrushFlowBySpacing.whole,
  _ => BrushFlowBySpacing.scaled,
};

/// Whether the tip under [prefix] is a 散布効果's.
bool _sprays(Map<String, Object?> variant, String prefix) =>
    _intOf(variant['${prefix}UseSpray']) == 1;

/// `TextureDensity` is the overlay strength in percent.
double _textureDensityOf(Map<String, Object?> variant) {
  final density = _doubleOf(variant['TextureDensity']);
  if (density == null || !density.isFinite) {
    return 1.0;
  }
  return (density / 100.0).clamp(0.0, 1.0).toDouble();
}

/// The input-source flags of an effector, or `null` when it carries none.
///
/// Most effectors are blobs: two header ints, then the flags. The rotation
/// effector is a bare int that IS the flags, with the same bit layout —
/// real files show 0x13 on a brush whose rotation follows pressure and 0xC3
/// on the one brush carrying a non-default random scale.
///
/// Bit 0x10 selects pen pressure, 0x20 pen tilt, 0x40 speed and 0x80
/// random — [BrushInputSource.effectorFlagBit] holds the table and how it
/// was settled. ⛔They are no longer "read and dropped": every source gets
/// its own curve and its own minimum (see [_effectorCurves]), and random
/// drives the jitters. ⛔Nor is 速度's curve "stored but not yet applied"
/// any more: the dab HAS a clock — the pen door normalizes px/s against
/// `AppInputSettings.speedReferencePixelsPerSecond` and `BrushDab.speed`
/// carries the ratio, which `brushInputValue` reads like any other source.
///
/// ↩️0x40 was first guessed here as "most likely stroke direction", on the
/// evidence that it only ever appeared on the rotation effector, then read
/// as 傾き off `물붓.sut` (2026-09-08), and is 速度 (F-456). ⛔Stroke
/// direction is still unmapped — do not reach for a bit when it comes up.
int? _effectorFlags(Object? effector) {
  if (effector is int) {
    return effector;
  }
  if (effector is Uint8List && effector.length >= 12) {
    return ByteData.sublistView(effector).getInt32(8);
  }
  return null;
}

/// Whether the effector answers to the RANDOM input (0x80).
bool _usesRandom(int? flags) => flags != null && (flags & 0x80) != 0;

/// A percentage column read as a 0..1 amplitude, but ONLY when its effector
/// says the random input is switched on.
///
/// 🚨THE GATE IS THE WHOLE POINT (「값이 있다 ≠ 켜져 있다」). Clip Studio parks
/// these scales at their defaults — 100 is the usual one — on brushes that
/// never randomise anything, so reading a scale without its effector turns
/// every tip in the library. Two pairs are shaped this way (the plain
/// rotation and the in-spray one), which is why the law is written once.
double _randomScaleRatio(
  Map<String, Object?> variant, {
  required String effector,
  required String scale,
}) {
  if (!_usesRandom(_effectorFlags(variant[effector]))) {
    return 0.0;
  }
  return ((_doubleOf(variant[scale]) ?? 0.0) / 100.0).clamp(0.0, 1.0).toDouble();
}

/// Every input source's curve on one effector, keyed by source.
///
/// ⛔Everything but pressure used to be dropped on the floor here, which is
/// what made a tilt-driven Clip Studio brush import as a plain one.
Map<BrushInputSource, BrushPressureCurve> _effectorCurves(Object? effector) {
  final flags = _effectorFlags(effector);
  if (flags == null) {
    return const {};
  }
  return {
    for (final source in BrushInputSource.values)
      if (flags & source.effectorFlagBit != 0)
        source: _effectorSourceCurve(effector, source),
  };
}

/// Which of the effector's two graph blocks is [source]'s, or null when
/// it has none and runs straight from its 最小値 (to its 最大値).
///
/// 🚨**TWO GRAPHS, 筆圧設定 AND 傾き設定, IN FIXED PLACES, ticked or not**
/// (📏F-456, 2026-10-23 — the user's screenshot of Clip Studio's
/// 影響元設定 window, and their five pencils): `int[8]` and `int[9]` are
/// the two blocks' byte lengths, the blocks follow the header in that
/// order, and a length of 0 is a graph the file left out. 鉛筆's 不透明度
/// ticks 筆圧 alone and still carries both. 速度 and ランダム have a
/// 最小値 and no graph — ランダム's is all it is read as (F-176-Q2).
/// ↩️A source's block was its rank among the TICKED sources, so a brush
/// that ticked 傾き alone read 筆圧's graph as its own.
int? _graphBlockOf(BrushInputSource source) => switch (source) {
  BrushInputSource.pressure => 0,
  BrushInputSource.tilt => 1,
  BrushInputSource.speed || BrushInputSource.random => null,
};

BrushPressureCurve _effectorSourceCurve(
  Object? effector,
  BrushInputSource source,
) {
  final minimum = _effectorMinimumRatio(
    effector,
    source.effectorMinimumIndex,
  ).clamp(0.0, 1.0).toDouble();
  final maximum = source == BrushInputSource.tilt
      ? _effectorTiltMaximum(effector)
      : 1.0;
  // The panel says the response runs from 最小値% to 最大値% as the graph
  // runs from 0 to 1 — which is what a curve's own [BrushPressureCurve.minimum]
  // and [BrushPressureCurve.maximum] mean, so the graph comes in as it is.
  // ↩️The floor used to be folded into the points (divided by the ceiling
  // first — 「THE FLOOR IS DIVIDED BY THE CEILING」), from before a curve
  // could hold one apart; the popup now shows it as its own slider.
  final block = _graphBlockOf(source);
  final stored = effector is Uint8List && block != null
      ? _effectorGraphPoints(effector, block)
      : null;
  if (stored == null) {
    return BrushPressureCurve.linearFrom(minimum, maximum: maximum);
  }
  // 傾き設定 runs 水平 → 垂直 left to right (the window's own axis labels),
  // and a 傾き input is how far the pen LEANS ([brushInputValue]), so its
  // graph comes in mirrored.
  final points = source == BrushInputSource.tilt
      ? [
          for (final point in stored.reversed)
            BrushCurvePoint(1.0 - point.x, point.y),
        ]
      : stored;
  // 📏Every graph in the eleven reference files runs from x 0 to x 1,
  // rising, inside the unit square (119 of them, 2026-10-23) — what a curve
  // asks of its points — so one that does not is not read: it comes in
  // straight, below. ↩️Its ends were padded — to (1, 1), then flat — and
  // its points sifted for a repeat 「Clip Studio pads unused slots」 with,
  // on no file's word: that reader scanned the tail for the block.
  try {
    return BrushPressureCurve(points, minimum: minimum, maximum: maximum);
  } on ArgumentError {
    // Never fail an import over a curve; the straight line is the honest
    // fallback the file already implies through its minimum.
    return BrushPressureCurve.linearFrom(minimum, maximum: maximum);
  }
}

/// 傾き's 最大値 as a multiplier.
///
/// Clip Studio offers a maximum on tilt and on nothing else (100–1000%), and
/// it sits at int[10] — measured 2026-09-08 beside the four minimums, against
/// two brushes and their panel screenshots. Absent, short, or at-or-below
/// 100% all mean 1.0: "never exceeds the base", which is what every curve
/// meant before maximums existed.
double _effectorTiltMaximum(Object? blob) {
  if (blob is! Uint8List || blob.length < 44) {
    return 1.0;
  }
  final percent = ByteData.sublistView(blob).getInt32(40);
  if (percent <= 100) {
    return 1.0;
  }
  return (percent / 100.0).clamp(1.0, 10.0).toDouble();
}

/// The points of graph [block] (0 = 筆圧設定, 1 = 傾き設定 — see
/// [_graphBlockOf]) as stored, every one of them, or null when the file
/// left that graph out or it does not read.
///
/// A block is `12 · count · 16` and then `count` (x, y) float64 pairs,
/// big-endian. ↩️Its FIRST point is stored like the rest: it was taken
/// for padding that had to be (0, 0), so a graph that starts anywhere
/// else — every falling one — was not seen as a graph at all (F-456).
List<BrushCurvePoint>? _effectorGraphPoints(Uint8List blob, int block) {
  if (blob.length < 44) {
    return null;
  }
  final data = ByteData.sublistView(blob);
  var start = data.getInt32(0);
  for (var before = 0; before < block; before += 1) {
    start += data.getInt32(32 + before * 4);
  }
  final length = data.getInt32(32 + block * 4);
  if (length < 12 || start < 44 || start + length > blob.length) {
    return null;
  }
  final count = data.getInt32(start + 4);
  if (data.getInt32(start) != 12 ||
      data.getInt32(start + 8) != 16 ||
      count < 2 ||
      12 + count * 16 > length) {
    return null;
  }
  final points = <BrushCurvePoint>[];
  for (var k = 0; k < count; k += 1) {
    final offset = start + 12 + k * 16;
    final x = data.getFloat64(offset);
    final y = data.getFloat64(offset + 8);
    if (!x.isFinite || !y.isFinite) {
      return null;
    }
    points.add(BrushCurvePoint(x, y));
  }
  return points;
}

/// One source's 최소치 percentage — the floor that source's curve lifts to.
///
/// 🚨**THERE ARE FOUR OF THESE, NOT ONE.** The blob stores a minimum per
/// input source at `int[3 + index]` in PANEL order (筆圧 · 傾き · 速度 ·
/// ランダム), and Clip Studio's own manual says so: TIPS #563 「各入力項目が
/// 最小値の時、設定してある数値を100としたときの何%で描画するかを設定します」
/// — 各入力項目, per input.
///
/// ⛔This used to read `int[3]` for everybody and call it "the pressure
/// floor". That was harmless for pressure and WRONG for random, which took
/// pressure's number as its own 最小値 (see [_effectorCurves]).
/// The fixtures could not catch it: `sut_decoder_test`'s `effector()` wrote
/// only `setInt32(12, …)`, so every synthetic blob had its four slots
/// collapsed into one and any index read the same value.
double _effectorMinimumRatio(Object? blob, int sourceIndex) {
  final offset = 12 + sourceIndex * 4;
  if (blob is! Uint8List || blob.length < offset + 4) {
    return 0.0;
  }
  final minimum = ByteData.sublistView(blob).getInt32(offset);
  return (minimum / 100.0).clamp(0.0, 1.0).toDouble();
}

/// A picture of a brush's as it is kept, and the long side it was drawn at.
typedef _Picture = ({BrushTipMask mask, int drawn});

/// Every picture [patternArray] names, in its order — the first under [maskId],
/// each further material under `[maskId]-2`, `-3`, … (a material named twice
/// is one mask, taken twice).
///
/// ↩️Only the earliest material was read, so a brush of several tips came
/// in with its first alone (F-176-Q3).
Future<List<_Picture>> _picturesOfArray(
  Object? patternArray, {
  required List<({String path, Uint8List data})> materials,
  required String maskId,
  required _BrushPart part,
}) async {
  if (patternArray is! Uint8List || materials.isEmpty) {
    if (patternArray != null) {
      _leftOut(part, 'is not embedded');
    }
    return const [];
  }
  final named = _materialsNamedBy(patternArray, materials);
  if (named.isEmpty) {
    _leftOut(part, 'reference not found');
    return const [];
  }
  final masks = <({String path, Uint8List data}), _Picture?>{};
  final tips = <_Picture>[];
  for (final material in named) {
    if (!masks.containsKey(material)) {
      masks[material] = await _pictureOf(
        material,
        id: masks.isEmpty ? maskId : '$maskId-${masks.length + 1}',
        part: part,
      );
    }
    if (masks[material] case final mask?) {
      tips.add(mask);
    }
  }
  return tips;
}

/// What a one-mask slot — the paper texture, the dual tip — keeps of
/// [masks]: the first, said aloud when the file names more (Clip Studio
/// lets a dual tip take turns too).
_Picture? _theOneOf(List<_Picture> masks, _BrushPart part) {
  if (masks.length > 1) {
    part.warnings.add(
      'Brush "${part.brushName}": ${part.describe} has ${masks.length} '
      'images; only the first is used.',
    );
  }
  return masks.firstOrNull;
}

/// One part of a brush being read — the brush, the part as a warning
/// words it, and where its warnings go.
typedef _BrushPart = ({
  String brushName,
  String describe,
  List<String> warnings,
});

/// Says [part] came in without it, for [why].
void _leftOut(_BrushPart part, String why) => part.warnings.add(
  'Brush "${part.brushName}": ${part.describe} $why; imported without it.',
);

/// 繰り返し方法, from `BrushPatternOrderType`.
///
/// 📏ALL SIX NUMBERS ARE MEASURED (2026-10-21, board F-176-Q5): the user
/// saved one brush six times in Clip Studio, the method alone changed —
/// 繰り返し 0 · 折り返し 1 · 繰り返さない 2 · ランダム 3 · 一巡のみ 4 ·
/// ランダムに一巡 5, the order Clip Studio lists them in.
/// ↩️Before, two facts bore that order out without pinning it: each
/// one-tip brush of the user's stores 0, and all six of their Cloud
/// brushes, which scatter their tips at random, store 3 (2026-10-18, ten
/// brushes). `BrushPatternOrderType2` beside it holds the same number in
/// all sixteen and is left unread.
BrushTipOrder _tipOrderOf(
  Map<String, Object?> variant, {
  required String brushName,
  required List<String> warnings,
}) {
  final stored = _intOf(variant['BrushPatternOrderType']) ?? 0;
  final order = switch (stored) {
    0 => BrushTipOrder.repeat,
    1 => BrushTipOrder.pingPong,
    2 => BrushTipOrder.holdLast,
    3 => BrushTipOrder.random,
    4 => BrushTipOrder.oneLap,
    5 => BrushTipOrder.shuffledLap,
    _ => null,
  };
  if (order == null) {
    warnings.add(
      'Brush "$brushName": its tips take turns in an unrecognised order '
      '(BrushPatternOrderType $stored); imported taking them in order.',
    );
  }
  return order ?? BrushTipOrder.repeat;
}

/// The material each entry of a Clip Studio material array names, in the
/// array's order.
///
/// The array is a big-endian u32 saying where its entries start, a u32
/// count, and the entries, each led by a u32 of its own length in bytes
/// that counts those four; an entry spells its material's paths in
/// UTF-16. 📏Read 2026-10-18 off the user's five brush files, tips,
/// textures and dual tips alike — 遠くの雲's array counts thirteen entries
/// and names thirteen materials.
///
/// ⚠️AN ENTRY IS MATCHED BY THE CATALOG PATH IT SPELLS, not by its layer
/// path: an installed material's layer path drops the `Install:` its
/// catalog path carries (ウェット水彩: `.:Paint110:…:data:material_0.layer`
/// beside `.:Install:Paint110:…`), so only the catalog path finds it.
List<({String path, Uint8List data})> _materialsNamedBy(
  Uint8List array,
  List<({String path, Uint8List data})> materials,
) {
  if (array.length < 8) {
    return const [];
  }
  final view = ByteData.sublistView(array);
  final count = view.getUint32(4);
  final named = <({String path, Uint8List data})>[];
  var offset = view.getUint32(0);
  for (var entry = 0; entry < count && offset + 4 <= array.length; entry += 1) {
    final length = view.getUint32(offset);
    if (length < 4 || offset + length > array.length) {
      break;
    }
    final text = _utf16Runs(
      Uint8List.sublistView(array, offset, offset + length),
    );
    ({String path, Uint8List data})? material;
    var earliest = -1;
    for (final candidate in materials) {
      final index = text.indexOf(candidate.path);
      if (index >= 0 && (earliest == -1 || index < earliest)) {
        earliest = index;
        material = candidate;
      }
    }
    if (material != null) {
      named.add(material);
    }
    offset += length;
  }
  return named;
}

/// [material]'s tip, kept as a mask — the tip itself ([sutMaterialTipCoverage]),
/// or, said aloud, its preview — or `null`, with a warning, when it holds
/// neither.
///
/// 🚨THE PREVIEW IS THE LARGEST IMAGE THAT HOLDS ANYTHING. Clip Studio's own
/// 鉛筆 · デッサン鉛筆 · ガッシュ carry each tip twice at one size, a blank
/// one first (measured 2026-10-25, board
/// an-imported-pencil-drops-its-second-brush). ↩️The first of two equal
/// areas came in, so those brushes came in drawing nothing at all.
Future<_Picture?> _pictureOf(
  ({String path, Uint8List data}) material, {
  required String id,
  required _BrushPart part,
}) async {
  final tip = sutMaterialTipCoverage(material.data);
  if (tip != null) {
    return (
      mask: await brushTipMaskFromCoverage(
        tip.coverage,
        size: (width: tip.width, height: tip.height),
        id: id,
      ),
      drawn: math.max(tip.width, tip.height),
    );
  }
  final pngs = _largestPngs(material.data);
  if (pngs.isEmpty) {
    _leftOut(part, 'material holds no readable image');
    return null;
  }
  for (final png in pngs) {
    final BrushTipMask mask;
    try {
      mask = await decodeBrushTipImage(png, id: id);
    } on Object catch (error) {
      _leftOut(part, 'image could not be decoded ($error)');
      return null;
    }
    if (mask.alpha.any((alpha) => alpha != 0)) {
      part.warnings.add(
        'Brush "${part.brushName}": ${part.describe} could not be read from '
        'its material; imported from its preview.',
      );
      return (mask: mask, drawn: mask.size);
    }
  }
  _leftOut(part, 'material holds a blank image alone');
  return null;
}

String _stripLayerSuffix(String path) {
  final index = path.indexOf(':data:');
  return index > 0 ? path.substring(0, index) : path;
}

/// Extracts the printable UTF-16 characters of [bytes] in both byte orders
/// (CSP writes the catalog paths little-endian, but be permissive).
String _utf16Runs(Uint8List bytes) {
  final buffer = StringBuffer();
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    final littleEndian = bytes[i] | (bytes[i + 1] << 8);
    if (littleEndian >= 0x20 && littleEndian < 0x7F) {
      buffer.writeCharCode(littleEndian);
    }
  }
  buffer.write('\n');
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    final bigEndian = (bytes[i] << 8) | bytes[i + 1];
    if (bigEndian >= 0x20 && bigEndian < 0x7F) {
      buffer.writeCharCode(bigEndian);
    }
  }
  return buffer.toString();
}

/// The largest embedded PNGs in a CSP material archive blob, in the order
/// they lie — its preview and any twin of its size; smaller PNGs are
/// smaller previews.
List<Uint8List> _largestPngs(Uint8List data) {
  final best = <Uint8List>[];
  var bestArea = 0;
  for (var i = 0; i + 26 < data.length; i += 1) {
    if (data[i] != 0x89 ||
        data[i + 1] != 0x50 ||
        data[i + 2] != 0x4E ||
        data[i + 3] != 0x47) {
      continue;
    }
    final view = ByteData.sublistView(data, i);
    final width = view.getUint32(16);
    final height = view.getUint32(20);
    final end = _pngEnd(data, i);
    if (end == null) {
      continue;
    }
    final area = width * height;
    if (area > bestArea) {
      bestArea = area;
      best.clear();
    }
    if (area > 0 && area == bestArea) {
      best.add(Uint8List.sublistView(data, i, end));
    }
    i = end - 1;
  }
  return best;
}

/// Walks PNG chunks from [start] to the end of IEND; `null` when corrupt.
int? _pngEnd(Uint8List data, int start) {
  var offset = start + 8;
  final view = ByteData.sublistView(data);
  while (offset + 8 <= data.length) {
    final length = view.getUint32(offset);
    final type = String.fromCharCodes(data, offset + 4, offset + 8);
    offset += 8 + length + 4;
    if (offset > data.length) {
      return null;
    }
    if (type == 'IEND') {
      return offset;
    }
  }
  return null;
}

// The PNG -> mask read (coverage from alpha and darkness, the >256px
// downscale, the centered-square padding) moved to
// `../brush_tip_image_codec.dart`, so a tip the user registers by hand and
// one that arrives inside a .sut are read by exactly the same rules.

String _hex(Uint8List bytes) {
  final buffer = StringBuffer();
  for (final value in bytes) {
    buffer.write(value.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

int? _intOf(Object? value) => value is int ? value : null;

double? _doubleOf(Object? value) {
  if (value is double) {
    return value;
  }
  if (value is int) {
    return value.toDouble();
  }
  return null;
}

/// The blend a Clip Studio DUAL tip combines with — the same 合成モード menu
/// index the main tip's `CompositeMode` uses, narrowed to the separable
/// half.
///
/// ⛔It reads through [_blendModeOf] rather than carrying its own table. The
/// menu is one menu; two transcriptions of it would be two chances to get
/// 加算 (index 12) wrong, and 12 is one of the two values actually found in
/// the user's files.
///
/// A mode with no separable form (通常/背景/消去, and the six from カラー比較
/// on that mix three colour channels) keeps the multiply and says so:
/// combining two COVERAGES has no question about pixels, alpha or a colour
/// of three for those to answer, and silently reinterpreting one would be
/// inventing a rule nobody asked for.
SeparableBlendMode _dualCompositeModeOf(
  Object? value, {
  required String brushName,
  required List<String> warnings,
}) {
  if (_intOf(value) == null) {
    return SeparableBlendMode.multiply;
  }
  final mode = _blendModeOf(value, brushName: brushName, warnings: warnings);
  final separable = mode.separable;
  if (separable != null) {
    return separable;
  }
  warnings.add(
    'Brush "$brushName": the dual tip\'s composite mode (${mode.label}) is '
    'not one two tips can be combined with; imported as multiply.',
  );
  return SeparableBlendMode.multiply;
}

/// A tip's way along the path as Clip Studio stores it: the first tip's
/// `Brush*` columns, or — under [prefix] `Dual` — the second tip's, which
/// are the same columns over again (`DualInterval` ↔ `BrushInterval`,
/// `DualThickness`, `DualRotation`, `DualUseSpray` …). One reader for both,
/// so the second tip's columns mean what the first tip's do.
///
/// [size] is the tip's size, and a stamp's — but where the tip sprays, how
/// far across it throws them, and the stamp's is 粒子サイズ, in pixels.
/// 🔬Drawn in Clip Studio, one file both ways (검증/메인PC 2026-12-31, board
/// an-imported-spray-brush-throws-its-whole-size): a brush of 200 with
/// particles of 10 lays stamps of 10 over 200, at 100 % 10 apart. ↩️The two
/// were read the other way round: one stamp of 200, thrown by 10.
///
/// 🔬ITS ANGLE RUNS CLOCKWISE, ours the other way: at 30 the right end of a
/// flat tip stands 30 degrees down (검증/메인PC 2026-12-31, card
/// every-column-of-a-clip-studio-brush-is-measured-or-guessed). ↩️Read as
/// ours, a slanted tip leaned the other way. And a whole turn of it: a
/// picture is not itself after half of one.
({
  double size,
  double spacing,
  double roundness,
  double angleDegrees,
  BrushTipRotationMode rotationMode,
  double angleJitter,
  double scatterRadiusRatio,
  int scatterCount,
  double? scatterBias,
})
_placementOf(
  Map<String, Object?> variant,
  String prefix, {
  required double size,
}) {
  final thicknessPercent = _doubleOf(variant['${prefix}Thickness']) ?? 100.0;

  // Spray mode scatters dabs around the stroke — and it is also the gate on
  // WHICH pair of rotation columns describes the tip's spin, so it is read
  // before either of them.
  final sprays = _sprays(variant, prefix);
  final (:rotation, :base, :angleJitter) = _spinOf(
    variant,
    prefix,
    sprays: sprays,
  );
  final turned = _squeezedAcross(variant, prefix) ? 90.0 : 0.0;
  var stamp = size;
  var scatterRadiusRatio = 0.0;
  var scatterCount = 1;
  double? scatterBias;
  if (sprays) {
    stamp = _pixelsOf(variant, '${prefix}SpraySize') ?? size;
    scatterRadiusRatio = (size / 2.0 / stamp)
        .clamp(0.0, BrushShape.maxScatterRadiusRatio)
        .toDouble();
    scatterCount = (_intOf(variant['${prefix}SprayDensity']) ?? 1).clamp(1, 16);
    scatterBias = _signedPercent(variant['${prefix}SprayBias']);
  }

  return (
    size: stamp,
    spacing: _spacingOf(variant, prefix),
    roundness: (thicknessPercent / 100.0).clamp(0.01, 1.0).toDouble(),
    angleDegrees: rotation.isFinite ? (turned - rotation) % 360.0 : turned,
    rotationMode: base,
    angleJitter: angleJitter,
    scatterRadiusRatio: scatterRadiusRatio,
    scatterCount: scatterCount,
    scatterBias: scatterBias,
  );
}

/// How far apart a tip's stamps stand, of the brush's size: the percent the
/// file holds where the brush's gap is 固定, else what Clip Studio works out
/// for 広い, 普通 or 狭い.
///
/// 📏THE PERCENT IS LEFT AS IT WAS WHERE THE GAP IS NOT 固定 (card
/// an-imported-brushs-automatic-gap-is-read-as-its-percent, 2026-12-31): of
/// thirty-one brushes read, twenty-two were not, most of them holding the
/// 10 a brush begins with. ↩️It was read for all of them.
///
/// 🔬In Clip Studio (검증/메인PC 2026-12-31, straight strokes of a plain nib,
/// ten of them measured and all ten met): 広い is three times 狭い and 普通
/// twice; 狭い is 14 % less a tenth of the hardness, 12 at the most; all of
/// it by the thickness, whichever way the nib is squeezed. A tip that is a
/// picture is as a nib of the hardest, whatever hardness the file holds and
/// whatever the picture (five of them measured), and the second tip as the
/// first.
double _spacingOf(Map<String, Object?> variant, String prefix) {
  final times = switch (_intOf(variant['${prefix}AutoIntervalType'])) {
    1 => 3,
    2 => 2,
    3 => 1,
    _ => null,
  };
  if (times == null) {
    final percent = _doubleOf(variant['${prefix}Interval']) ?? 25.0;
    return percent.isFinite && percent > 0
        ? (percent / 100.0).clamp(0.01, 10.0).toDouble()
        : 0.25;
  }
  final hardness = _doubleOf(variant['${prefix}Hardness']) ?? 100.0;
  final thickness = _doubleOf(variant['${prefix}Thickness']) ?? 100.0;
  final narrow = _intOf(variant['${prefix}UsePatternImage']) == 1
      ? 4.0
      : math.min(12.0, 14.0 - hardness.clamp(0.0, 100.0) / 10.0);
  return (times * narrow / 100.0 * thickness / 100.0)
      .clamp(BrushShape.minSpacing, BrushShape.maxSpacing)
      .toDouble();
}

/// Whether 厚さ squeezes the tip from its sides, not from above and below as
/// this app's roundness does — of a tip that is squeezed at all, or by the
/// pen.
///
/// 🔬A nib of 25 % stands upright where the column holds 0, 水平, and lies
/// level where it holds 1, 垂直; a square picture is squeezed the same way
/// (검증/메인PC 2026-12-31, card
/// every-column-of-a-clip-studio-brush-is-measured-or-guessed). ↩️The column
/// went unread, and every flat tip lay level. So such a tip is stood on its
/// side and turned back up by its angle, the picture of one that is a
/// picture with it ([BrushTipMask.turnedAQuarter]): what presses on it from
/// above and below then is what did from its sides.
bool _squeezedAcross(Map<String, Object?> variant, String prefix) {
  final thickness = _doubleOf(variant['${prefix}Thickness']) ?? 100.0;
  return _intOf(variant['${prefix}VerticalThicknes']) != 1 &&
      (thickness < 100.0 ||
          _effectorCurves(variant['${prefix}ThicknessEffector']).isNotEmpty);
}

/// How far a tip is turned, what that goes by, and how far it is thrown at
/// random, read from the rotation columns that describe it — which, whether
/// it [sprays] decides.
({double rotation, BrushTipRotationMode base, double angleJitter}) _spinOf(
  Map<String, Object?> variant,
  String prefix, {
  required bool sprays,
}) {
  // 🚨A SPRAY BRUSH'S PARTICLES SPIN BY THEIR OWN PAIR OF COLUMNS. Measured
  // on the user's real files (2026-09-10): the only two brushes of twenty
  // with `BrushUseSpray = 1` — `Sampled Brush 4 3` and `ウェット水彩` — PARK
  // the plain pair (`BrushRotationEffector = 3`, no random bit) and put the
  // real setting in `BrushRotationEffectorInSpray = 129`, the same 0x80.
  // Reading only the plain pair imported `Sampled Brush 4 3`'s 69% particle
  // spin as ZERO, which is a scatter brush whose stamps all face one way.
  //
  // ⚠️THE GATE IS `BrushUseSpray`, not the presence of the in-spray columns:
  // every non-spray brush in the sample parks them at 3 / 100, and a brush
  // that really does spin its tip without spray says so in the plain pair
  // (鉛筆R at 45%).
  // 🔬A brush that sets BOTH turns its particles by their own columns alone
  // (검증/메인PC 2026-12-31, drawn: 60 and 0 stand at 0, 60 and 30 at 30) —
  // but by 散布全体の向き, 256, which adds the brush's to them (0, and 90).
  //
  // ⚠️Both effectors are bare ints rather than blobs, and both carry the same
  // input-source bits; both scales are percentages of a full turn.
  final (:effector, :scale) = sprays
      ? (
          effector: '${prefix}RotationEffectorInSpray',
          scale: '${prefix}RotationRandomInSpray',
        )
      : (
          effector: '${prefix}RotationEffector',
          scale: '${prefix}RotationRandomScale',
        );
  final own = _doubleOf(variant['${prefix}Rotation']) ?? 0.0;
  final flags = _effectorFlags(variant[effector]) ?? 0;
  final withTheSpread = sprays && flags & 0x100 != 0;
  return (
    rotation: sprays
        ? (_doubleOf(variant['${prefix}RotationInSpray']) ?? 0.0) +
              (withTheSpread ? own : 0.0)
        : own,
    base: _rotationBaseOf(
      withTheSpread
          ? _effectorFlags(variant['${prefix}RotationEffector']) ?? 0
          : flags,
    ),
    angleJitter: _randomScaleRatio(variant, effector: effector, scale: scale),
  );
}

/// 向き's own source, one of four in Clip Studio's window: 🔬16 for
/// ペンの向き, 32 for ペン軸の回転, 64 for 線の方向 and none of them for なし,
/// each beside random's 0x80 (검증/메인PC 2026-12-31, saved one by one).
/// ↩️The random bit alone was read, and a tip that follows the line stood
/// still.
BrushTipRotationMode _rotationBaseOf(int flags) => switch (flags & 0x70) {
  0x10 => BrushTipRotationMode.penTilt,
  0x20 => BrushTipRotationMode.penTwist,
  0x40 => BrushTipRotationMode.direction,
  _ => BrushTipRotationMode.fixed,
};
