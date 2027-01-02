import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_anti_alias.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_correction.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_flow_by_spacing.dart';
import 'package:anicel/src/models/brush_in_and_out.dart';
import 'package:anicel/src/models/brush_input_source.dart';
import 'package:anicel/src/models/brush_paper_levels.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/brush_texture_mode.dart';
import 'package:anicel/src/models/brush_tip_falloff.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/brush_tip_order.dart';
import 'package:anicel/src/models/brush_tip_rotation_mode.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/separable_blend_mode.dart';
import 'package:anicel/src/services/brush_import_result.dart';
import 'package:anicel/src/services/sut/sut_decoder.dart';
import 'package:sqlite3/sqlite3.dart';
import '../helpers/a_dab_laid_alone.dart';
import '../helpers/project_scratch_folder.dart';
import '../helpers/temp_dir.dart';
import 'import/clip_test_builder.dart';

/// The 最小値 of [s]'s ランダム row for [target], or null when it has none.
double? randomFloor(BrushSettings s, BrushPressureTarget target) =>
    s.shape.curveFor(target, BrushInputSource.random)?.minimum;

/// Builds synthetic Clip Studio brush databases mirroring the real layout
/// (verified against CSP 1.x/3.x exports): `Node` tool entries, `Variant`
/// parameter rows (schema varies across versions — fixtures use a subset),
/// and `MaterialFile` rows whose FileData embeds PNGs.
void main() {
  late Directory tempDirectory;
  var fixtureIndex = 0;

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('sut_decoder_test');
    fixtureIndex = 0;
  });

  tearDown(() => deleteTempQuietly(tempDirectory));

  /// What [result] says of anything but its previews: the fixture's
  /// materials hold a preview alone, and each says so.
  List<String> noted(BrushImportResult result) => [
    for (final warning in result.warnings)
      if (!warning.endsWith('imported from its preview.')) warning,
  ];

  /// An effector blob as Clip Studio writes one: a 44-byte header — the
  /// flags at `int[2]`, the four 最小値 at `int[3..6]`, the two graph
  /// blocks' byte lengths at `int[8]` and `int[9]`, 傾き's 最大値 at
  /// `int[10]` — then the 筆圧設定 block and the 傾き設定 block, each
  /// `12 · count · 16` and every one of its points, the first included.
  /// `int[1]` is the 0x1F0 the user's pencils carry; nothing reads it.
  ///
  /// 🚨**THE FOUR MINIMUM SLOTS ARE WRITTEN SEPARATELY**, at `int[3..6]` in
  /// panel order (筆圧 · 傾き · 速度 · ランダム).
  ///
  /// ⛔This used to write `minimumPercent` to `int[3]` and nothing else, so
  /// every synthetic blob had its four slots collapsed into one — and a
  /// decoder reading the WRONG slot read the right number anyway. That is
  /// exactly how the decoder once took pressure's floor as random's
  /// amplitude and no test complained. A fixture that cannot express the
  /// defect cannot catch it.
  ///
  /// 🚨**THE TWO GRAPHS GO IN WHATEVER THE FLAGS TICK**, as 鉛筆's 不透明度
  /// carries both while ticking 筆圧 alone. ↩️This wrote one curve, for
  /// the first ticked source, with its first point left implied — so it
  /// could not tell a decoder reading a graph by its RANK among the ticked
  /// sources from one reading it by its place, and could not hold a graph
  /// that starts anywhere but (0, 0) (F-456).
  Uint8List effector(
    int flags, {
    int minimumPercent = 0,
    int? tiltMinimumPercent,
    int? speedMinimumPercent,
    int? randomMinimumPercent,
    int tiltMaximumPercent = 100,
    List<(double, double)>? pressureGraph,
    List<(double, double)>? tiltGraph,
  }) {
    Uint8List block(List<(double, double)>? points) {
      if (points == null) {
        return Uint8List(0);
      }
      final bytes = ByteData(12 + points.length * 16)
        ..setInt32(0, 12)
        ..setInt32(4, points.length)
        ..setInt32(8, 16);
      for (var i = 0; i < points.length; i += 1) {
        bytes
          ..setFloat64(12 + i * 16, points[i].$1)
          ..setFloat64(20 + i * 16, points[i].$2);
      }
      return bytes.buffer.asUint8List();
    }

    final pressure = block(pressureGraph);
    final tilt = block(tiltGraph);
    final header = ByteData(44)
      ..setInt32(0, 44)
      ..setInt32(4, 0x1f0)
      ..setInt32(8, flags)
      ..setInt32(12, minimumPercent)
      ..setInt32(16, tiltMinimumPercent ?? 0)
      ..setInt32(20, speedMinimumPercent ?? 0)
      ..setInt32(24, randomMinimumPercent ?? 0)
      ..setInt32(32, pressure.length)
      ..setInt32(36, tilt.length)
      ..setInt32(40, tiltMaximumPercent);
    return Uint8List.fromList([
      ...header.buffer.asUint8List(),
      ...pressure,
      ...tilt,
    ]);
  }

  Uint8List u32(int value) =>
      (ByteData(4)..setUint32(0, value)).buffer.asUint8List();

  Uint8List utf16le(String text) => Uint8List.fromList([
    for (final unit in text.codeUnits) ...[unit & 0xFF, unit >> 8],
  ]);

  /// A Clip Studio material array naming [entries] in order, laid out the
  /// way the user's files are (📏2026-10-18): a big-endian u32 saying where
  /// the entries start and a u32 count, then each entry led by its own
  /// length — its layer path, a name and its catalog path inside.
  Uint8List patternArrayOf(List<({String layer, String catalog})> entries) {
    final builder = BytesBuilder()
      ..add(u32(8))
      ..add(u32(entries.length));
    for (final entry in entries) {
      final layer = utf16le(entry.layer);
      final catalog = utf16le(entry.catalog);
      final body = BytesBuilder()
        ..add(u32(layer.length))
        ..add(layer)
        ..add(u32(2))
        ..add(u32(0))
        ..add(u32(catalog.length))
        ..add(catalog);
      builder
        ..add(u32(4 + body.length))
        ..add(body.toBytes());
    }
    return builder.toBytes();
  }

  /// One material's entry, its layer path under its catalog path.
  ({String layer, String catalog}) entryOf(String catalogPath) =>
      (layer: '$catalogPath:data:material_0.layer', catalog: catalogPath);

  /// The array naming one material, as most brushes' do.
  Uint8List patternArray(String catalogPath) =>
      patternArrayOf([entryOf(catalogPath)]);

  /// PNG bytes for a [width]x[height] opaque black rectangle.
  Future<Uint8List> blackPng(int width, int height) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()..color = const ui.Color(0xFF000000),
    );
    final image = await recorder.endRecording().toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  /// PNG bytes for a [width]x[height] image with nothing on it.
  Future<Uint8List> blankPng(int width, int height) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder);
    final image = await recorder.endRecording().toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  Future<String> buildFixture({
    required Uint8List tipPng,
    Uint8List? thumbnailPng,
    Uint8List? texturePng,
    // The texture's whole material, in the place of a preview alone.
    Uint8List? textureMaterial,
    Uint8List? dualPng,
    String catalogPath = '.:36:43:fixture-tip-catalog',
    String textureCatalogPath = '.:25:01:fixture-texture-catalog',
    String dualCatalogPath = '.:77:88:fixture-dual-catalog',
    bool includeMaterial = true,
    int brushSizeUnit = 0,
    int sizeEffectorFlags = 0x10,
    int sizeEffectorMinimum = 59,
    int sizeEffectorRandomMinimum = 0,
    List<(double, double)>? sizePressureGraph,
    // F-456: the whole size effector, for a test that sets what the
    // arguments above do not reach.
    Uint8List? sizeEffector,
    int flowEffectorFlags = 0x30,
    int flowEffectorMinimum = 0,
    int flowEffectorRandomMinimum = 0,
    int thicknessEffectorFlags = 0x00,
    int thicknessEffectorMinimum = 0,
    int thicknessEffectorRandomMinimum = 0,
    int intervalEffectorFlags = 0x00,
    int intervalEffectorMinimum = 0,
    int intervalEffectorRandomMinimum = 0,
    int rotationEffector = 0x03,
    int rotationRandomScale = 100,
    int useSpray = 0,
    double spraySize = 200.0,
    int sprayBias = 0,
    int spraySizeEffectorFlags = 0x00,
    int spraySizeEffectorMinimum = 0,
    double rotation = 200.0,
    double? rotationInSpray,
    int rotationEffectorInSpray = 0x03,
    int rotationRandomInSpray = 100,
    double dualSize = 30.0,
    int dualFlow = 100,
    int? dualAdjustsFlow,
    int syncDualBrushSize = 0,
    int compositeMode = 0,
    int useWaterColor = 0,
    int mixColor = 50,
    int mixAlpha = 50,
    int mixColorExtension = 10,
    // Null stands for a file written before the column existed; 3 (強) is
    // what Clip Studio's own G펜 stores.
    int? antiAlias = 3,
    // F-176-Q3: further tips' materials, the arrays to store in place of the
    // ones naming one material alone, and the 繰り返し方法 number.
    List<({String catalogPath, String originalPath, Uint8List png})>
        moreTipMaterials = const [],
    Uint8List? tipArray,
    Uint8List? dualArray,
    int? patternOrderType,
    int? flickerReduction,
    // F-418: the rest of the 補正 group, null where the file says nothing.
    int? sharpenCorner,
    int? flickerReductionBySpeed,
    int? flickerReductionBySpeedType,
    int? useRevision,
    double? revision,
    int? revisionBySpeed,
    int? revisionByViewScale,
    int? revisionBezier,
    // The dual tip's 合成モード index, null where the file says nothing.
    int? dualCompositeMode,
    // The second tip's own way along the path — its `Brush*` columns over
    // again under `Dual`, null where the file says nothing.
    double? dualInterval,
    int? dualThickness,
    double? dualRotation,
    double? dualRotationInSpray,
    int? dualUseSpray,
    double? dualSpraySize,
    int? dualSprayDensity,
    int? dualSprayBias,
    // Gouache card Q9: 絵の具量's and 絵の具濃度's own 影響元.
    int mixColorEffectorFlags = 0x00,
    int mixColorEffectorMinimum = 0,
    int mixAlphaEffectorFlags = 0x00,
    int mixAlphaEffectorMinimum = 0,
    // テクスチャ濃度's 影響元.
    int textureDensityEffectorFlags = 0x00,
    int textureDensityEffectorMinimum = 0,
    // The 紙質適用方法 index, null where the file says nothing.
    int? textureCompositeMode,
  }) async {
    // Unique per call: a test that builds several fixtures would otherwise
    // reopen the first one and fail on its existing tables.
    fixtureIndex += 1;
    final path = '${tempDirectory.path}/fixture$fixtureIndex.sut';
    final database = sqlite3.open(path);
    database.execute('''
      CREATE TABLE Node(_PW_ID INTEGER PRIMARY KEY, NodeUuid BLOB,
        NodeName TEXT, NodeVariantID INTEGER);
      CREATE TABLE Variant(_PW_ID INTEGER PRIMARY KEY, VariantID INTEGER,
        Opacity INTEGER, BrushSize REAL, BrushFlow INTEGER,
        BrushHardness INTEGER, BrushInterval REAL, BrushThickness INTEGER,
        BrushRotation REAL, BrushUsePatternImage INTEGER,
        BrushPatternImageArray BLOB, BrushSizeEffector BLOB,
        BrushOpacityEffector BLOB, BrushFlowEffector BLOB,
        BrushUseSpray INTEGER, BrushSpraySize REAL,
        BrushSprayDensity INTEGER, TextureImage BLOB,
        TextureScale2 REAL, TextureDensity INTEGER,
        TextureReverseDensity INTEGER, TextureBrightness INTEGER,
        TextureContrast INTEGER,
        BrushSizeUnit INTEGER, BrushRotationEffector INTEGER,
        BrushRotationRandomScale INTEGER,
        BrushRotationEffectorInSpray INTEGER,
        BrushRotationRandomInSpray INTEGER, UseDualBrush INTEGER,
        DualUsePatternImage INTEGER, DualPatternImageArray BLOB,
        DualSize REAL, SyncDualBrushSize INTEGER, DualFlow INTEGER,
        BrushUseWaterColor INTEGER, BrushMixColor INTEGER,
        BrushMixAlpha INTEGER, BrushMixColorExtension INTEGER,
        BrushThicknessEffector BLOB, BrushIntervalEffector BLOB,
        CompositeMode INTEGER, AntiAlias INTEGER,
        BrushPatternOrderType INTEGER, FlickerReduction INTEGER,
        BrushSharpenCorner INTEGER, FlickerReductionBySpeed INTEGER,
        FlickerReductionBySpeedType INTEGER, BrushUseRevision INTEGER,
        BrushRevision REAL, BrushRevisionBySpeed INTEGER,
        BrushRevisionByViewScale INTEGER, BrushRevisionBezier INTEGER,
        DualBrushCompositeMode INTEGER, DualInterval REAL,
        DualThickness INTEGER, DualRotation REAL, DualUseSpray INTEGER,
        DualSpraySize REAL, DualSprayDensity INTEGER,
        BrushMixColorEffector BLOB, BrushMixAlphaEffector BLOB,
        BrushAdjustFlowByInterval INTEGER, TextureCompositeMode INTEGER,
        BrushBlendPatternByDarken INTEGER, DualBlendPatternByDarken INTEGER,
        DualBlendPatternByDarken2 INTEGER,
        TextureDensityEffector BLOB, BrushSpraySizeEffector BLOB,
        BrushSprayBias INTEGER, DualSprayBias INTEGER,
        BrushVerticalThicknes INTEGER DEFAULT 1,
        DualVerticalThicknes INTEGER DEFAULT 1,
        BrushRotationInSpray REAL, DualRotationInSpray REAL,
        TextureStressDensity INTEGER, TextureForPlot INTEGER,
        DualAdjustFlowByInterval INTEGER,
        BrushUseIn INTEGER, BrushUseOut INTEGER, BrushInLength REAL,
        BrushOutLength REAL, BrushInLengthUnit INTEGER,
        BrushOutLengthUnit INTEGER, BrushInOutType INTEGER,
        BrushInOutTarget BLOB);
      CREATE TABLE MaterialFile(_PW_ID INTEGER PRIMARY KEY,
        CatalogPath TEXT, OriginalPath TEXT, FileData BLOB);
    ''');

    // Group root: no variant -> skipped.
    database.execute(
      'INSERT INTO Node(_PW_ID, NodeUuid, NodeName, NodeVariantID) '
      "VALUES (1, x'00', '', NULL)",
    );
    // Sampled brush.
    database.execute(
      'INSERT INTO Node(_PW_ID, NodeUuid, NodeName, NodeVariantID) '
      'VALUES (2, ?, ?, 9)',
      [Uint8List.fromList(List<int>.generate(16, (i) => i + 1)), '테스트 브러시'],
    );
    database.execute(
      'INSERT INTO Variant(VariantID, Opacity, BrushSize, BrushFlow, '
      'BrushHardness, BrushInterval, BrushThickness, '
      'BrushUsePatternImage, BrushPatternImageArray, BrushSizeEffector, '
      'BrushOpacityEffector, BrushFlowEffector, BrushUseSpray, '
      'BrushSpraySize, BrushSprayDensity, TextureImage, TextureScale2, '
      'TextureDensity, TextureReverseDensity, TextureBrightness, '
      'TextureContrast, BrushSizeUnit, BrushRotationEffector, '
      'BrushRotationRandomScale, BrushRotationEffectorInSpray, '
      'BrushRotationRandomInSpray, UseDualBrush, DualUsePatternImage, '
      'DualPatternImageArray, DualSize, SyncDualBrushSize, DualFlow, '
      'BrushUseWaterColor, BrushMixColor, BrushMixAlpha, '
      'BrushMixColorExtension, BrushThicknessEffector, '
      'BrushIntervalEffector, CompositeMode, AntiAlias, '
      'BrushPatternOrderType, FlickerReduction, BrushSharpenCorner, '
      'FlickerReductionBySpeed, FlickerReductionBySpeedType, '
      'BrushUseRevision, BrushRevision, BrushRevisionBySpeed, '
      'BrushRevisionByViewScale, BrushRevisionBezier, '
      'DualBrushCompositeMode, DualInterval, DualThickness, DualRotation, '
      'DualUseSpray, DualSpraySize, DualSprayDensity, '
      'BrushMixColorEffector, BrushMixAlphaEffector, '
      'TextureCompositeMode, TextureDensityEffector, '
      'BrushSpraySizeEffector, BrushSprayBias, DualSprayBias, '
      'BrushRotation, BrushRotationInSpray, DualRotationInSpray, '
      'DualAdjustFlowByInterval) '
      'VALUES (9, 80, 50.0, 60, 70, 15.0, 40, 1, ?, ?, ?, ?, '
      '?, ?, 4, ?, 182.0, 90, 1, -40, 30, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '
      '?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '
      '?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        tipArray ?? patternArray(catalogPath),
        sizeEffector ??
            effector(
              sizeEffectorFlags,
              minimumPercent: sizeEffectorMinimum,
              randomMinimumPercent: sizeEffectorRandomMinimum,
              pressureGraph: sizePressureGraph,
            ),
        effector(0x00),
        effector(
          flowEffectorFlags,
          minimumPercent: flowEffectorMinimum,
          randomMinimumPercent: flowEffectorRandomMinimum,
        ),
        useSpray,
        spraySize,
        if (texturePng == null && textureMaterial == null)
          null
        else
          patternArray(textureCatalogPath),
        brushSizeUnit,
        rotationEffector,
        rotationRandomScale,
        rotationEffectorInSpray,
        rotationRandomInSpray,
        if (dualPng == null) 0 else 1,
        if (dualPng == null) 0 else 1,
        if (dualPng == null)
          null
        else
          dualArray ?? patternArray(dualCatalogPath),
        dualSize,
        syncDualBrushSize,
        dualFlow,
        useWaterColor,
        mixColor,
        mixAlpha,
        mixColorExtension,
        effector(
          thicknessEffectorFlags,
          minimumPercent: thicknessEffectorMinimum,
          randomMinimumPercent: thicknessEffectorRandomMinimum,
        ),
        effector(
          intervalEffectorFlags,
          minimumPercent: intervalEffectorMinimum,
          randomMinimumPercent: intervalEffectorRandomMinimum,
        ),
        compositeMode,
        antiAlias,
        patternOrderType,
        flickerReduction,
        sharpenCorner,
        flickerReductionBySpeed,
        flickerReductionBySpeedType,
        useRevision,
        revision,
        revisionBySpeed,
        revisionByViewScale,
        revisionBezier,
        dualCompositeMode,
        dualInterval,
        dualThickness,
        dualRotation,
        dualUseSpray,
        dualSpraySize,
        dualSprayDensity,
        effector(
          mixColorEffectorFlags,
          minimumPercent: mixColorEffectorMinimum,
        ),
        effector(
          mixAlphaEffectorFlags,
          minimumPercent: mixAlphaEffectorMinimum,
        ),
        textureCompositeMode,
        effector(
          textureDensityEffectorFlags,
          minimumPercent: textureDensityEffectorMinimum,
        ),
        effector(
          spraySizeEffectorFlags,
          minimumPercent: spraySizeEffectorMinimum,
        ),
        sprayBias,
        dualSprayBias,
        rotation,
        rotationInSpray,
        dualRotationInSpray,
        dualAdjustsFlow,
      ],
    );
    // Round brush without pattern data.
    database.execute(
      'INSERT INTO Node(_PW_ID, NodeUuid, NodeName, NodeVariantID) '
      'VALUES (3, ?, ?, 12)',
      [Uint8List.fromList(List<int>.generate(16, (i) => 40 + i)), 'Round Pen'],
    );
    database.execute(
      'INSERT INTO Variant(VariantID, Opacity, BrushSize, BrushHardness, '
      'BrushInterval) VALUES (12, 100, 8.0, 90, 8.0)',
    );

    if (includeMaterial) {
      // FileData: junk + a small thumbnail PNG + the (larger) tip PNG.
      final fileData = BytesBuilder();
      fileData.add(ascii.encode('catalog.zip'));
      fileData.add(Uint8List(21));
      if (thumbnailPng != null) {
        fileData.add(thumbnailPng);
        fileData.add(Uint8List(9));
      }
      fileData.add(tipPng);
      fileData.add(Uint8List(15));
      database.execute(
        'INSERT INTO MaterialFile(CatalogPath, OriginalPath, FileData) '
        'VALUES (?, ?, ?)',
        [catalogPath, '$catalogPath:data:material_0.layer', fileData.toBytes()],
      );
      for (final material in moreTipMaterials) {
        database.execute(
          'INSERT INTO MaterialFile(CatalogPath, OriginalPath, FileData) '
          'VALUES (?, ?, ?)',
          [
            material.catalogPath,
            material.originalPath,
            Uint8List.fromList([
              ...ascii.encode('catalog.zip'),
              ...Uint8List(17),
              ...material.png,
              ...Uint8List(3),
            ]),
          ],
        );
      }
      if (dualPng != null) {
        final dualData = BytesBuilder();
        dualData.add(ascii.encode('catalog.zip'));
        dualData.add(Uint8List(11));
        dualData.add(dualPng);
        dualData.add(Uint8List(5));
        database.execute(
          'INSERT INTO MaterialFile(CatalogPath, OriginalPath, FileData) '
          'VALUES (?, ?, ?)',
          [
            dualCatalogPath,
            '$dualCatalogPath:data:material_0.layer',
            dualData.toBytes(),
          ],
        );
      }
      if (texturePng != null || textureMaterial != null) {
        final textureData = BytesBuilder();
        if (textureMaterial != null) {
          textureData.add(textureMaterial);
        } else {
          textureData.add(ascii.encode('catalog.zip'));
          textureData.add(Uint8List(13));
          textureData.add(texturePng!);
          textureData.add(Uint8List(7));
        }
        database.execute(
          'INSERT INTO MaterialFile(CatalogPath, OriginalPath, FileData) '
          'VALUES (?, ?, ?)',
          [
            textureCatalogPath,
            '$textureCatalogPath:data:material_0.layer',
            textureData.toBytes(),
          ],
        );
      }
    }
    database.close();
    return path;
  }

  test('imports sampled and round brushes with mapped parameters', () async {
    final path = await buildFixture(
      tipPng: await blackPng(6, 4),
      thumbnailPng: await blackPng(2, 2),
      texturePng: await blackPng(8, 8),
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(noted(result), isEmpty);
    expect(result.presets, hasLength(2));

    final sampled = result.presets.first;
    expect(sampled.id.value, 'sut-0102030405060708090a0b0c0d0e0f10');
    expect(sampled.name, '테스트 브러시');
    final s = sampled.settings;
    expect(s.size, 50.0);
    expect(s.opacity, closeTo(0.8, 1e-9));
    expect(s.flow, closeTo(0.6, 1e-9));
    expect(s.hardness, closeTo(0.7, 1e-9));
    expect(s.spacing, closeTo(0.15, 1e-9));
    expect(s.roundness, closeTo(0.4, 1e-9));
    expect(s.angleDegrees, closeTo(160.0, 1e-9)); // 200 clockwise
    // BB-3 curve mapping: size effector 0x10 with minimum 59% becomes the
    // line (0, 0.59)-(1, 1); the flow effector's 0x30 now lands on its OWN
    // flow channel (it used to be OR-merged into opacity); the opacity
    // effector (0x00) stays pressure-free.
    expect(s.sizePressureCurve, BrushPressureCurve.linearFrom(0.59));
    expect(s.opacityPressureCurve, isNull);
    expect(s.flowPressureCurve, BrushPressureCurve.identity());
    expect(s.scatterRadiusRatio, 0, reason: 'its 散布 is off');
    expect(s.scatterCount, 1);
    expect(s.scatterBias, isNull);
    // Paper texture joins its own material; scale 182% and density 90%.
    expect(s.textureMaskSource, isNotNull);
    expect(s.textureMaskSource!.size, 8);
    expect(s.textureScale, closeTo(1.82, 1e-9));
    expect(s.textureDensity, closeTo(0.9, 1e-9));
    // 🚨THE LEVELS ARE CARRIED, NOT BAKED — 濃度反転 / 明るさ / コントラスト
    // arrive as three brush settings, so the panel can show and change them.
    // Baking them into the mask on the way in was what made them unreachable.
    expect(s.textureInvert, isTrue);
    expect(s.textureBrightness, closeTo(-0.4, 1e-9));
    expect(s.textureContrast, closeTo(0.3, 1e-9));
    expect(s.textureLevels, BrushPaperLevels.shifted);
    expect(s.textureMask, isNot(same(s.textureMaskSource)));

    // The larger PNG is the tip (the 2x2 one is a thumbnail); 6x4 pads to
    // a centered 6x6 square, black-opaque pixels become full coverage.
    final mask = s.tipMask!;
    expect(mask.size, 6);
    expect(mask.alpha[0], 0); // padded top row
    expect(mask.alpha[1 * 6 + 2], 255);
    expect(mask.alpha[5 * 6 + 2], 0); // padded bottom row

    final round = result.presets[1];
    expect(round.name, 'Round Pen');
    expect(round.settings.tipMask, isNull);
    expect(round.settings.size, 8.0);
    expect(round.settings.hardness, closeTo(0.9, 1e-9));
    expect(round.settings.sizePressureCurve, isNull);
  });

  test('the whole stroke takes the paper once, unless 描点ごとに適用 is '
      'on', () async {
    Future<bool> onStroke(int? stored, {bool paper = true}) async {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        texturePng: paper ? await blackPng(8, 8) : null,
      );
      sqlite3.open(path)
        ..execute('UPDATE Variant SET TextureForPlot = ?', [stored])
        ..close();
      return (await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      )).presets.first.settings.textureOnStroke;
    }

    expect(await onStroke(0), isTrue);
    expect(await onStroke(null), isTrue);
    expect(await onStroke(1), isFalse);
    expect(await onStroke(0, paper: false), isFalse);
  });

  test('its stamps stand a pixel apart at the least, as much less as they '
      'are flat, a spray\'s too', () async {
    for (final (sprays, thickness, gap) in [
      (0, 100, 1.0),
      (0, 60, 0.6),
      (0, 30, 0.5),
      (1, 100, 1.0),
      (1, 60, 0.6),
      (1, 10, 0.5),
    ]) {
      final path = await buildFixture(tipPng: await blackPng(4, 4));
      sqlite3.open(path)
        ..execute(
          'UPDATE Variant SET BrushUseSpray = ?, BrushThickness = ?',
          [sprays, thickness],
        )
        ..close();
      final s = (await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      )).presets.first.settings;
      expect(
        s.shape.leastStampGap,
        gap,
        reason: 'sprays $sprays, $thickness thick',
      );
    }
  });

  test('濃度強調 spreads the paper, and only where it is on', () async {
    for (final (stored, levels) in [
      (1, BrushPaperLevels.stressed),
      (0, BrushPaperLevels.shifted),
    ]) {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        texturePng: await blackPng(8, 8),
      );
      sqlite3.open(path)
        ..execute('UPDATE Variant SET TextureStressDensity = ?', [stored])
        ..close();
      final s = (await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      )).presets.first.settings;
      expect(s.textureLevels, levels, reason: '$stored');
    }
  });

  // Board an-imported-pencil-drops-its-second-brush (2026-10-25): Clip
  // Studio's 鉛筆 · デッサン鉛筆 · ガッシュ carry each tip twice at one size,
  // a blank one first, and came in drawing nothing.
  test('🚨a blank twin of the tip\'s size is not the tip', () async {
    final path = await buildFixture(
      tipPng: await blackPng(6, 4),
      thumbnailPng: await blankPng(6, 4),
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(noted(result), isEmpty);
    expect(
      result.presets.first.settings.tipMask!.alpha[1 * 6 + 2],
      255,
      reason: 'the inked image, not the blank one before it',
    );
  });

  group('📏the tip itself (Q4)', () {
    /// [fixture]'s tip material holding [material] for its FileData.
    void holding(String fixture, Uint8List material) {
      sqlite3.open(fixture)
        ..execute('UPDATE MaterialFile SET FileData = ?', [material])
        ..close();
    }

    test('a material that reads comes in from the tip, not its preview, and '
        'says nothing', () async {
      final path = await buildFixture(tipPng: await blackPng(4, 4));
      final plane = Uint8List(40 * 20)..fillRange(0, 40 * 20, 200);
      holding(
        path,
        sutMaterialBytes({
          'data/material_0.layer': sutMaterialLayerBytes(
            tempDirectory,
            offscreens: [
              (
                attribute: offscreenAttributeBytes(
                  width: 40,
                  height: 20,
                  columns: 1,
                  rows: 1,
                  colourChannels: 0,
                ),
                blocks: blockRecordsBytes({
                  0: Uint8List(256 * 256)
                    ..setAll(0, [
                      for (var y = 0; y < 20; y += 1) ...[
                        ...plane.sublist(y * 40, (y + 1) * 40),
                        ...Uint8List(216),
                      ],
                    ]),
                }),
              ),
            ],
          ),
          'thumbnail/thumbnail.png': await blackPng(4, 4),
        }),
      );

      final result = await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      );

      expect(result.warnings, isEmpty);
      final mask = result.presets.first.settings.tipMask!;
      expect(mask.size, 40, reason: 'the tip\'s 40, not the preview\'s 4');
      expect(mask.alpha.reduce(math.max), 200);
    });

    test('a material that does not read comes in from its preview, and says '
        'so', () async {
      final path = await buildFixture(tipPng: await blackPng(6, 4));

      final result = await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      );

      expect(result.presets.first.settings.tipMask, isNotNull);
      expect(
        result.warnings,
        contains(
          'Brush "테스트 브러시": tip bitmap could not be read from its material; '
          'imported from its preview.',
        ),
      );
    });
  });

  // 🗣️brush-in-and-out (유저 2026-11-01): Q1 「크기 · 농도, 길이 지정 하나」.
  group('入り抜き', () {
    // Clip Studio's twenty-one, in the order the user's four brushes carry
    // them.
    const ids = [
      112, 1001, 1021, 1041, 1051, 1082, 1084, 1093, 1100, 1104, 1106, //
      1108, 1132, 1134, 50112, 51001, 51021, 51041, 51051, 51132, 51134,
    ];
    Uint8List target(Map<int, (int, int)> ticked) {
      final data = ByteData(12 + ids.length * 12)
        ..setInt32(0, 12)
        ..setInt32(4, ids.length)
        ..setInt32(8, 12);
      for (var n = 0; n < ids.length; n++) {
        final (on, minimum) = ticked[ids[n]] ?? (0, 0);
        data
          ..setInt32(12 + n * 12, ids[n])
          ..setInt32(16 + n * 12, on)
          ..setInt32(20 + n * 12, minimum);
      }
      return data.buffer.asUint8List();
    }

    Future<(BrushInAndOut, List<String>)> read(
      Map<String, Object?> columns,
    ) async {
      final path = await buildFixture(tipPng: await blackPng(4, 4));
      final database = sqlite3.open(path);
      for (final MapEntry(:key, :value) in columns.entries) {
        // The sampled brush's own, the first that comes in.
        database.execute(
          'UPDATE Variant SET $key = ? WHERE VariantID = 9',
          [value],
        );
      }
      database.close();
      final result = await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      );
      return (
        result.presets.first.settings.inAndOut,
        [
          for (final warning in result.warnings)
            if (warning.contains('start and end')) warning,
        ],
      );
    }

    const lengths = {
      'BrushInLength': 20.0,
      'BrushOutLength': 35.0,
      'BrushInLengthUnit': 0,
      'BrushOutLengthUnit': 0,
      'BrushInOutType': 0,
    };

    test('入り and 抜き come in as lengths, with what they leave of the size '
        'and of the 濃度', () async {
      final (inAndOut, warnings) = await read({
        ...lengths,
        'BrushUseIn': 1,
        'BrushUseOut': 1,
        'BrushInOutTarget': target({1001: (1, 0), 1021: (1, 40)}),
      });
      expect(
        inAndOut,
        const BrushInAndOut(
          inLength: 20,
          outLength: 35,
          sizeMinimum: 0,
          flowMinimum: 0.4,
          rounded: true,
        ),
      );
      expect(warnings, isEmpty);
    });

    test('one that is off keeps no length, and what it does not reach it '
        'takes nothing of', () async {
      final (inAndOut, _) = await read({
        ...lengths,
        'BrushUseIn': 0,
        'BrushUseOut': 1,
        'BrushInOutTarget': target({}),
      });
      expect(
        inAndOut,
        const BrushInAndOut(
          outLength: 35,
          sizeMinimum: 1,
          flowMinimum: 1,
          rounded: true,
        ),
      );
    });

    test('off at both ends it is none, whatever the file keeps — and so is '
        'a file without it', () async {
      final (off, warnings) = await read({
        ...lengths,
        'BrushUseIn': 0,
        'BrushUseOut': 0,
        'BrushInOutTarget': target({1041: (1, 0)}),
      });
      expect(off, BrushInAndOut.none);
      expect(warnings, isEmpty);
      expect((await read({})).$1, BrushInAndOut.none);
    });

    test('⛔set by percent or fade, or in another unit, it comes in without '
        'them, and says so', () async {
      for (final columns in [
        {...lengths, 'BrushInOutType': 1},
        {...lengths, 'BrushInOutType': 2},
        {...lengths, 'BrushOutLengthUnit': 2},
      ]) {
        final (inAndOut, warnings) = await read({
          ...columns,
          'BrushUseIn': 1,
          'BrushUseOut': 1,
          'BrushInOutTarget': target({1001: (1, 0)}),
        });
        expect(inAndOut, BrushInAndOut.none, reason: '$columns');
        expect(warnings, hasLength(1), reason: '$columns');
      }
    });

    test('what else it reaches is left out, and said', () async {
      final (inAndOut, warnings) = await read({
        ...lengths,
        'BrushUseIn': 1,
        'BrushUseOut': 0,
        'BrushInOutTarget': target({1001: (1, 10), 1041: (1, 0)}),
      });
      expect(
        inAndOut,
        const BrushInAndOut(inLength: 20, sizeMinimum: 0.1, rounded: true),
      );
      expect(warnings.single, contains('1041'));
    });
  });

  group('🗣️BrushAdjustFlowByInterval (Q3)', () {
    Future<BrushFlowBySpacing> flowBy(int? stored) async {
      final path = await buildFixture(tipPng: await blackPng(4, 4));
      sqlite3.open(path)
        ..execute('UPDATE Variant SET BrushAdjustFlowByInterval = ?', [stored])
        ..close();
      final result = await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      );
      return result.presets.first.settings.flowBySpacing;
    }

    test('0 lays each stamp whole', () async {
      expect(await flowBy(0), BrushFlowBySpacing.whole);
    });

    test('1 scales it, as a file without the column does', () async {
      expect(await flowBy(1), BrushFlowBySpacing.scaled);
      expect(await flowBy(null), BrushFlowBySpacing.scaled);
    });
  });

  // Card an-imported-brushs-automatic-gap-is-read-as-its-percent.
  group('📏a gap of 広い, 普通 or 狭い is worked out, not the percent left in '
      'the file', () {
    Future<BrushSettings> read(
      Map<String, num?> columns, {
      bool dual = false,
    }) async {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        dualPng: dual ? await blackPng(10, 10) : null,
      );
      final database = sqlite3.open(path)
        ..execute('ALTER TABLE Variant ADD COLUMN BrushAutoIntervalType')
        ..execute('ALTER TABLE Variant ADD COLUMN DualAutoIntervalType')
        ..execute('ALTER TABLE Variant ADD COLUMN DualHardness');
      for (final MapEntry(key: column, :value) in columns.entries) {
        database.execute('UPDATE Variant SET $column = ?', [value]);
      }
      database.close();
      final result = await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      );
      return result.presets.first.settings;
    }

    test('a plain nib\'s, as measured in Clip Studio: by its hardness and '
        'its thickness', () async {
      for (final (type, hardness, thickness, percent) in [
        (1, 100, 100, 12.0),
        (2, 100, 100, 8.0),
        (3, 100, 100, 4.0),
        (1, 95, 100, 13.5),
        (1, 60, 100, 24.0),
        (2, 60, 100, 16.0),
        (1, 30, 100, 33.0),
        (1, 1, 100, 36.0),
        (2, 1, 100, 24.0),
        (3, 1, 100, 12.0),
        (1, 100, 50, 6.0),
        (1, 100, 10, 1.2),
      ]) {
        final settings = await read({
          'BrushUsePatternImage': 0,
          'BrushAutoIntervalType': type,
          'BrushInterval': 20,
          'BrushHardness': hardness,
          'BrushThickness': thickness,
        });
        expect(
          settings.spacing,
          closeTo(percent / 100, 1e-9),
          reason: 'type $type, hardness $hardness, thickness $thickness',
        );
      }
    });

    test('a picture\'s, whatever hardness the file holds', () async {
      for (final hardness in [1, 81, 100]) {
        final settings = await read({
          'BrushUsePatternImage': 1,
          'BrushAutoIntervalType': 3,
          'BrushInterval': 20,
          'BrushHardness': hardness,
          'BrushThickness': 100,
        });
        expect(settings.spacing, closeTo(0.04, 1e-9), reason: '$hardness');
      }
    });

    test('固定 is the percent, as a file without the column is', () async {
      for (final type in [0, null]) {
        final settings = await read({
          'BrushAutoIntervalType': type,
          'BrushInterval': 20,
          'BrushThickness': 50,
        });
        // Of the size alone, however thin the nib.
        expect(settings.spacing, closeTo(0.2, 1e-9), reason: '$type');
      }
    });

    test('the second tip\'s is its own', () async {
      final settings = await read({
        'BrushAutoIntervalType': 0,
        'BrushInterval': 20,
        'DualAutoIntervalType': 2,
        'DualInterval': 10,
      }, dual: true);
      expect(settings.spacing, closeTo(0.2, 1e-9));
      expect(settings.shape.dualSpacing, closeTo(0.08, 1e-9));
    });
  });

  test('what a brush has on that this app has not is named as it comes in, '
      'its second tip\'s where it has one', () async {
    const columns = [
      ('BrushUseWaterEdge', '水彩境界'),
      ('BrushRibbon', 'リボン'),
      ('BrushContinuousPlot', '連続吹き付け'),
      ('BrushChangePatternColor', 'ブラシ先端の色の変化'),
      ('BrushChangeStrokeColor', 'ストロークの色の変化'),
      ('BrushPatternReverseHorizontal', 'ブラシ先端の反転'),
      ('BrushPatternReverseVertical', 'ブラシ先端の反転'),
      ('BrushSprayUseFixedPoint', '散布の固定位置'),
      ('DualTextureImage', '2番目のブラシの紙質'),
      ('DualRibbon', '2番目のブラシのリボン'),
    ];
    Future<List<String>> told(String? asked, {required bool dual}) async {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        dualPng: dual ? await blackPng(10, 10) : null,
        useSpray: 1,
        sizeEffectorFlags: 0x00,
      );
      final database = sqlite3.open(path);
      for (final (column, _) in columns) {
        database.execute('ALTER TABLE Variant ADD COLUMN $column');
        if (column != 'DualTextureImage') {
          database.execute('UPDATE Variant SET $column = 0');
        }
      }
      if (asked != null) {
        database.execute('UPDATE Variant SET $asked = 1 WHERE VariantID = 9');
      }
      database.close();
      return noted(
        await decodeSutBrushFile(
          File(path).readAsBytesSync(),
          sourceName: 'fixture',
        ),
      );
    }

    expect(await told(null, dual: true), isEmpty);
    for (final (column, name) in columns) {
      expect((await told(column, dual: true)).single, contains(' $name,'));
      if (column.startsWith('Dual')) {
        expect(await told(column, dual: false), isEmpty, reason: column);
      }
    }
  });

  test('…nor the way it mixes, or what throws its spray: named where it '
      'mixes, and where it sprays', () async {
    Future<List<String>> told({
      int mixes = 0,
      int? way,
      int? mode,
      int sprays = 0,
      int sizeBy = 0x00,
      int particleBy = 0x00,
    }) async {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        useWaterColor: mixes,
        useSpray: sprays,
        sizeEffectorFlags: sizeBy,
        sizeEffectorMinimum: 0,
        spraySizeEffectorFlags: particleBy,
      );
      sqlite3.open(path)
        ..execute('ALTER TABLE Variant ADD COLUMN BrushWaterColor INTEGER')
        ..execute(
          'ALTER TABLE Variant ADD COLUMN BrushColorMixingMode INTEGER',
        )
        ..execute(
          'UPDATE Variant SET BrushWaterColor = ?, BrushColorMixingMode = ?',
          [way, mode],
        )
        ..close();
      return noted(
        await decodeSutBrushFile(
          File(path).readAsBytesSync(),
          sourceName: 'fixture',
        ),
      );
    }

    expect((await told(mixes: 1, way: 1)).single, contains(' にじみ,'));
    expect((await told(mixes: 1, mode: 3)).single, contains(' 混色モード,'));
    for (final (sizeBy, particleBy) in [(0x10, 0x00), (0x00, 0x10)]) {
      expect(
        (await told(
          sprays: 1,
          sizeBy: sizeBy,
          particleBy: particleBy,
        )).single,
        contains(' 散布の広がりの影響元,'),
      );
    }

    expect(await told(way: 1, mode: 3), isEmpty, reason: 'it does not mix');
    expect(await told(mixes: 1, way: 0, mode: 0), isEmpty);
    expect(
      await told(mixes: 1, way: 2),
      isEmpty,
      reason: '色重ね lays all but what 色混ぜ does',
    );
    expect(await told(sizeBy: 0x10), isEmpty, reason: 'it does not spray');
    expect(
      await told(sprays: 1, sizeBy: 0x10, particleBy: 0x10),
      isEmpty,
      reason: 'the spread goes with the particle, as it does here',
    );
  });

  // Card every-column-of-a-clip-studio-brush-is-measured-or-guessed,
  // 2026-12-31: each saved and stamped in Clip Studio.
  group('🔬the way a tip lies is Clip Studio\'s', () {
    Future<BrushSettings> read(
      Map<String, num?> columns, {
      Uint8List? tip,
      bool dual = false,
    }) async {
      final path = await buildFixture(
        tipPng: tip ?? await blackPng(4, 4),
        dualPng: dual ? await blackPng(10, 10) : null,
      );
      final database = sqlite3.open(path)
        ..execute('ALTER TABLE Variant ADD COLUMN DualRotationEffector');
      for (final MapEntry(key: column, :value) in columns.entries) {
        database.execute('UPDATE Variant SET $column = ?', [value]);
      }
      database.close();
      final result = await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      );
      return result.presets.first.settings;
    }

    test('a flat nib stands upright, or lies level by its column, and its '
        'angle runs clockwise', () async {
      for (final (vertical, degrees, ours) in [
        (1, 0, 0.0),
        (1, 45, 315.0),
        (1, 30, 330.0),
        (0, 0, 90.0),
        (0, 45, 45.0),
        (null, 0, 90.0),
      ]) {
        final settings = await read({
          'BrushUsePatternImage': 0,
          'BrushThickness': 25,
          'BrushVerticalThicknes': vertical,
          'BrushRotation': degrees,
        });
        expect(
          (settings.angleDegrees, settings.roundness),
          (ours, 0.25),
          reason: '$vertical at $degrees',
        );
      }
    });

    /// Twenty across, its upper half black.
    Future<Uint8List> blackAbove() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawRect(
        const ui.Rect.fromLTWH(0, 0, 20, 10),
        ui.Paint()..color = const ui.Color(0xFF000000),
      );
      final image = await recorder.endRecording().toImage(20, 20);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data!.buffer.asUint8List();
    }

    test('🚨a picture is squeezed from its sides standing as it stood, '
        'laid as the pen lays it', () async {
      for (final (thickness, vertical, across, down) in [
        (100, 0, 40, 20),
        (50, 0, 20, 20),
        (50, 1, 40, 10),
      ]) {
        final settings = await read({
          'BrushSize': 40,
          'BrushThickness': thickness,
          'BrushVerticalThicknes': vertical,
          'BrushRotation': 0,
          'BrushRotationEffector': 3,
        }, tip: await blackAbove());
        final laid = dabsLaidAlone([
          BrushDab(
            center: CanvasPoint(x: 100, y: 100),
            color: 0xFF000000,
            size: 40,
            opacity: 1,
            flow: 1,
            hardness: 1,
            tipShape: BrushTipShape.round,
            pressure: 1,
            sequence: 0,
            roundness: settings.roundness,
            angleDegrees: settings.angleDegrees,
            tipMask: settings.tipMask,
          ),
        ]);
        final inked = [
          for (final MapEntry(key: at, value: alpha) in laid.entries)
            if (alpha > 0.5) at,
        ];
        final columns = {for (final (x, _) in inked) x};
        final rows = {for (final (_, y) in inked) y};
        final reason = '$thickness, $vertical';
        expect(columns.length, closeTo(across, 2), reason: reason);
        expect(rows.length, closeTo(down, 2), reason: reason);
        expect(rows.every((y) => y <= 101), isTrue, reason: '$reason: above');
      }
    });

    test('squeezed by the pen alone it is on its side too, and one squeezed '
        'by nothing is as it was drawn', () async {
      final path = await buildFixture(
        tipPng: await blackAbove(),
        thicknessEffectorFlags: 0x10,
      );
      sqlite3.open(path)
        ..execute(
          'UPDATE Variant SET BrushThickness = 100, BrushRotation = 0, '
          'BrushVerticalThicknes = 0',
        )
        ..close();
      final pressed = (await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      )).presets.first.settings;
      expect(pressed.angleDegrees, 90);
      final whole = await read({
        'BrushThickness': 100,
        'BrushVerticalThicknes': 0,
        'BrushRotation': 270,
      }, tip: await blackAbove());
      expect(whole.angleDegrees, 90, reason: 'a whole turn is kept');
      expect(whole.tipMask, isNot(pressed.tipMask));
      expect(whole.tipMask!.turnedAQuarter, pressed.tipMask);
    });

    test('so is the second tip\'s picture, by its own columns', () async {
      Future<BrushSettings> squeezed(int vertical) async {
        final path = await buildFixture(
          tipPng: await blackPng(4, 4),
          dualPng: await blackAbove(),
          dualThickness: 50,
        );
        sqlite3.open(path)
          ..execute('UPDATE Variant SET DualVerticalThicknes = ?', [vertical])
          ..close();
        return (await decodeSutBrushFile(
          File(path).readAsBytesSync(),
          sourceName: 'fixture',
        )).presets.first.settings;
      }

      final (upright, across) = (await squeezed(1), await squeezed(0));
      expect((upright.dualAngleDegrees, across.dualAngleDegrees), (0, 90));
      expect(across.dualMask, isNot(upright.dualMask));
      expect(across.dualMask, upright.dualMask!.turnedAQuarter);
    });

    test('a picture its array names twice is turned once', () async {
      const catalog = '.:36:43:fixture-tip-catalog';
      final path = await buildFixture(
        tipPng: await blackAbove(),
        tipArray: patternArrayOf([entryOf(catalog), entryOf(catalog)]),
      );
      sqlite3.open(path)
        ..execute('UPDATE Variant SET BrushVerticalThicknes = 0')
        ..close();
      final tips = (await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      )).presets.first.settings.tips;
      expect(tips, hasLength(2));
      expect(identical(tips.first, tips.last), isTrue);
    });

    test('the second tip lies by its own columns', () async {
      final settings = await read({
        'BrushThickness': 100,
        'BrushRotation': 0,
        'DualThickness': 50,
        'DualVerticalThicknes': 1,
        'DualRotation': 30,
        'DualRotationEffector': 67,
      }, dual: true);
      expect((settings.angleDegrees, settings.dualAngleDegrees), (0, 330));
      expect(settings.rotationMode, BrushTipRotationMode.fixed);
      expect(
        settings.shape.dualRotationMode,
        BrushTipRotationMode.direction,
      );
    });

    test('向き goes by the line, the pen\'s lean or its turn, thrown at '
        'random or not', () async {
      for (final (stored, base) in [
        (3, BrushTipRotationMode.fixed),
        (19, BrushTipRotationMode.penTilt),
        (35, BrushTipRotationMode.penTwist),
        (67, BrushTipRotationMode.direction),
      ]) {
        for (final random in [0, 0x80]) {
          final settings = await read({
            'BrushRotationEffector': stored | random,
            'BrushRotationRandomScale': 50,
          });
          expect(settings.rotationMode, base, reason: '$stored | $random');
          expect(
            settings.angleJitter,
            random == 0 ? 0 : 0.5,
            reason: '$stored | $random',
          );
        }
      }
    });
  });

  group('ブラシ先端同士を比較暗で合成', () {
    Future<BrushSettings> read(
      Map<String, int?> columns, {
      bool dual = false,
    }) async {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        dualPng: dual ? await blackPng(10, 10) : null,
      );
      final database = sqlite3.open(path);
      for (final MapEntry(key: column, :value) in columns.entries) {
        database.execute('UPDATE Variant SET $column = ?', [value]);
      }
      database.close();
      final result = await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      );
      return result.presets.first.settings;
    }

    test('a brush that asks for it keeps its darkest dab', () async {
      for (final (stored, keeps) in [(1, true), (0, false), (null, false)]) {
        final settings = await read({'BrushBlendPatternByDarken': stored});
        expect(settings.keepsDarkestDab, keeps, reason: '$stored');
        expect(settings.dualKeepsDarkestDab, isFalse, reason: '$stored');
      }
    });

    test('its second tip has its own say, the later column over the '
        'first', () async {
      for (final (first, later, keeps) in [
        (1, null, true),
        (0, 1, true),
        (1, 0, false),
        (null, null, false),
      ]) {
        final settings = await read({
          'DualBlendPatternByDarken': first,
          'DualBlendPatternByDarken2': later,
        }, dual: true);
        expect(settings.dualMask, isNotNull, reason: 'fixture premise');
        expect(
          settings.dualKeepsDarkestDab,
          keeps,
          reason: '$first, then $later',
        );
        expect(settings.keepsDarkestDab, isFalse);
      }
    });
  });

  test('a material that holds a blank image alone comes in without it, and '
      'says so', () async {
    final path = await buildFixture(tipPng: await blankPng(4, 4));
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(result.presets.first.settings.tipMask, isNull);
    expect(
      result.warnings,
      contains(
        endsWith(
          'tip bitmap material holds a blank image alone; imported without '
          'it.',
        ),
      ),
    );
  });

  test('🚨every tip a brush names comes in, in its array\'s order '
      '(F-176-Q3)', () async {
    const second = '.:36:44:second-tip';
    const third = '.:36:45:third-tip';
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      moreTipMaterials: [
        (
          catalogPath: second,
          originalPath: '$second:data:material_0.layer',
          png: await blackPng(6, 6),
        ),
        (
          catalogPath: third,
          originalPath: '$third:data:material_0.layer',
          png: await blackPng(8, 8),
        ),
      ],
      tipArray: patternArrayOf([
        entryOf(third),
        entryOf('.:36:43:fixture-tip-catalog'),
        entryOf(third),
        entryOf(second),
      ]),
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(noted(result), isEmpty);
    final tips = result.presets.first.settings.tips;
    expect([for (final tip in tips) tip.size], [8, 4, 8, 6]);
    const base = 'sut-0102030405060708090a0b0c0d0e0f10-tip';
    expect(
      [for (final tip in tips) tip.id],
      [base, '$base-2', base, '$base-3'],
    );
    expect(identical(tips[0], tips[2]), isTrue, reason: 'one mask, twice');
  });

  test('⚠️an installed material is found by the catalog path its entry '
      'spells — its layer path drops the Install:', () async {
    const installed = '.:Install:Paint110:fixture-installed';
    const layer = '.:Paint110:fixture-installed:data:material_0.layer';
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      moreTipMaterials: [
        (
          catalogPath: installed,
          originalPath: layer,
          png: await blackPng(6, 6),
        ),
      ],
      tipArray: patternArrayOf([(layer: layer, catalog: installed)]),
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(noted(result), isEmpty);
    final tips = result.presets.first.settings.tips;
    expect([for (final tip in tips) tip.size], [6]);
  });

  test('🚨a material with an EMPTY catalog path is found by its layer path '
      '(F-456 — 색연필)', () async {
    // The user's 색연필 stores '' as the catalog path and its array spells
    // the layer path alone. ↩️Only a MISSING catalog path fell back, so the
    // tip came in as a plain circle.
    const layer = '.:Paint003:fixture-colored:data:material.layer';
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      moreTipMaterials: [
        (catalogPath: '', originalPath: layer, png: await blackPng(6, 6)),
      ],
      tipArray: patternArrayOf([(layer: layer, catalog: '')]),
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    final tips = result.presets.first.settings.tips;
    expect([for (final tip in tips) tip.size], [6]);
  });

  test('繰り返し方法 comes in by the number Clip Studio stores', () async {
    // All six measured off one brush the user saved six times, the method
    // alone changed (board F-176-Q5, 2026-10-21).
    final orders = <BrushTipOrder>[];
    for (final stored in [null, 0, 1, 2, 3, 4, 5]) {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        patternOrderType: stored,
      );
      final result = await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      );
      expect(noted(result), isEmpty, reason: '$stored');
      orders.add(result.presets.first.settings.tipOrder);
    }

    expect(orders, [
      BrushTipOrder.repeat,
      BrushTipOrder.repeat,
      BrushTipOrder.pingPong,
      BrushTipOrder.holdLast,
      BrushTipOrder.random,
      BrushTipOrder.oneLap,
      BrushTipOrder.shuffledLap,
    ]);
  });

  test('an unrecognised 繰り返し方法 warns and takes the tips in order', () async {
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      patternOrderType: 9,
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(result.presets.first.settings.tipOrder, BrushTipOrder.repeat);
    expect(noted(result), [contains('BrushPatternOrderType 9')]);
  });

  test('a dual tip naming two images keeps the first, and says so', () async {
    const dual = '.:77:88:fixture-dual-catalog';
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      dualPng: await blackPng(10, 10),
      dualArray: patternArrayOf([
        entryOf(dual),
        entryOf('.:36:43:fixture-tip-catalog'),
      ]),
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(result.presets.first.settings.dualMask!.size, 10);
    expect(noted(result), [contains('only the first is used')]);
  });

  test('the effector response curve imports as a curve', () async {
    // Clip Studio keeps the 筆압설정 graph in the effector's tail. The
    // minimum is a SEPARATE control — a slider beside the graph — so the
    // graph comes in as it is stored and the floor rides beside it
    // (F-176-Q2), landing the stored y of 0 on the minimum and 1 on full.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      sizeEffectorMinimum: 40,
      sizePressureGraph: const [
        (0.0, 0.0),
        (0.25, 0.1),
        (0.75, 0.9),
        (1.0, 1.0),
      ],
    );
    final curve = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings.sizePressureCurve!;

    expect(curve.points, [
      const BrushCurvePoint(0.0, 0.0),
      const BrushCurvePoint(0.25, 0.1),
      const BrushCurvePoint(0.75, 0.9),
      const BrushCurvePoint(1.0, 1.0),
    ]);
    expect(curve.minimum, 0.4);
    expect(curve.evaluate(0.0), closeTo(0.4, 1e-12));
  });

  test('an untouched graph still reduces to the straight line', () async {
    // Clip Studio writes a two-point block for a brush that never edited
    // the graph; that has to stay byte-identical to the old floor line, or
    // every already-imported brush shifts underfoot.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      sizeEffectorMinimum: 59,
      sizePressureGraph: const [(0.0, 0.0), (1.0, 1.0)],
    );
    final curve = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings.sizePressureCurve;

    expect(curve, BrushPressureCurve.linearFrom(0.59));
  });

  test('🚨a graph that does not start at the origin keeps its first point '
      '(F-456)', () async {
    // ↩️The first stored point was taken for padding that had to be (0, 0),
    // so a falling graph was not seen as a graph at all and came in as the
    // straight line up.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      sizePressureGraph: const [(0.0, 1.0), (0.5, 0.2), (1.0, 0.0)],
    );
    final curve = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings.sizePressureCurve!;

    expect(curve.points, const [
      BrushCurvePoint(0.0, 1.0),
      BrushCurvePoint(0.5, 0.2),
      BrushCurvePoint(1.0, 0.0),
    ]);
  });

  test('a graph that does not run from 0 to 1 comes in straight — no file '
      'has one, so nothing says how to finish it', () async {
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      sizeEffectorMinimum: 59,
      sizePressureGraph: const [(0.2, 0.0), (0.7, 0.9), (1.0, 1.0)],
    );
    final curve = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings.sizePressureCurve;

    expect(curve, BrushPressureCurve.linearFrom(0.59));
  });

  group('🚨傾き (F-456 — Clip Studio\'s 影響元設定 window and the user\'s '
      'pencils)', () {
    const pressureGraph = [(0.0, 0.0), (0.5, 0.9), (1.0, 1.0)];
    // 水平 → 垂直, the way Clip Studio's 傾き設定 graph runs.
    const tiltGraph = [(0.0, 0.2), (0.4, 0.6), (1.0, 1.0)];
    // The same graph over how far the pen LEANS — mirrored.
    const leanPoints = [
      BrushCurvePoint(0.0, 1.0),
      BrushCurvePoint(0.6, 0.6),
      BrushCurvePoint(1.0, 0.2),
    ];

    Future<BrushSettings> decoded(Uint8List sizeEffector) async {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        sizeEffector: sizeEffector,
      );
      return (await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      )).presets.first.settings;
    }

    test('0x20 ticked alone reads the SECOND graph, as 傾き, between its '
        'own 最小値 and 最大値', () async {
      // ↩️A graph was the rank of its source among the ticked ones, so 傾き
      // ticked alone read 筆圧設定 as its own — and 0x20 was 速度.
      final s = await decoded(
        effector(
          0x20,
          minimumPercent: 70,
          tiltMinimumPercent: 30,
          tiltMaximumPercent: 300,
          pressureGraph: pressureGraph,
          tiltGraph: tiltGraph,
        ),
      );
      final tilt = s.shape.curveFor(
        BrushPressureTarget.size,
        BrushInputSource.tilt,
      )!;

      expect(tilt.points, leanPoints);
      expect(tilt.minimum, closeTo(0.3, 1e-12));
      expect(tilt.maximum, closeTo(3.0, 1e-12));
      expect(s.sizePressureCurve, isNull, reason: '筆圧 is not ticked');
    });

    test('筆圧 and 傾き ticked together each read their own graph', () async {
      final s = await decoded(
        effector(
          0x30,
          pressureGraph: pressureGraph,
          tiltGraph: tiltGraph,
        ),
      );

      expect(s.sizePressureCurve!.points, const [
        BrushCurvePoint(0.0, 0.0),
        BrushCurvePoint(0.5, 0.9),
        BrushCurvePoint(1.0, 1.0),
      ]);
      expect(
        s.shape
            .curveFor(BrushPressureTarget.size, BrushInputSource.tilt)!
            .points,
        leanPoints,
      );
    });

    test('0x40 is 速度 — a straight line from its 最小値, whatever graphs '
        'the file carries', () async {
      final s = await decoded(
        effector(
          0x40,
          speedMinimumPercent: 25,
          pressureGraph: pressureGraph,
          tiltGraph: tiltGraph,
        ),
      );

      expect(
        s.shape.curveFor(BrushPressureTarget.size, BrushInputSource.speed),
        BrushPressureCurve.linearFrom(0.25),
      );
      expect(
        s.shape.curveFor(BrushPressureTarget.size, BrushInputSource.tilt),
        isNull,
      );
    });
  });

  test('the effector minimum applies to opacity and flow too', () async {
    // These used to import as a bare identity curve, throwing the floor
    // away: ウェット水彩 asks for an opacity floor of 10%.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      flowEffectorFlags: 0x10,
      flowEffectorMinimum: 10,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(s.flowPressureCurve, BrushPressureCurve.linearFrom(0.10));
  });

  test('random input source drives the jitters', () async {
    // 🚨THE PRESSURE SLOTS CARRY DECOY VALUES. Random's floor lives at
    // int[6] and pressure's at int[3]; before 2026-09-09 the decoder read
    // int[3] for both, and this test could not tell because the fixture
    // wrote one number into every slot. Now the two disagree on purpose —
    // if the reader slips back to pressure's slot, the floors come out
    // 0.07 / 0.45 instead of 0.2 / 0.04 and this fails.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      sizeEffectorFlags: 0x80,
      sizeEffectorMinimum: 7,
      sizeEffectorRandomMinimum: 20,
      flowEffectorFlags: 0x80,
      flowEffectorMinimum: 45,
      flowEffectorRandomMinimum: 4,
      rotationEffector: 0xC3,
      rotationRandomScale: 45,
      // The PLAIN rotation pair is what this asserts, and the plain pair is
      // what a brush without spray uses — see the two spray tests below.
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    // Clip Studio wanders between 최소치% and 100% — its ランダム row, which is
    // each setting's own row here, floor and all (F-176-Q2).
    expect(randomFloor(s, BrushPressureTarget.size), closeTo(0.2, 1e-9));
    // Flow has a row of its own — it used to fold into opacity's jitter.
    expect(randomFloor(s, BrushPressureTarget.flow), closeTo(0.04, 1e-9));
    expect(randomFloor(s, BrushPressureTarget.opacity), isNull);
    // The rotation effector is a bare int carrying the same 0x80 bit.
    expect(s.angleJitter, closeTo(0.45, 1e-9));
    // Thickness IS roundness, so its random source squashes the tip.
    expect(
      randomFloor(s, BrushPressureTarget.roundness),
      isNull,
      reason: 'inert without the random bit',
    );
    // The random bit does not imply a pressure curve.
    expect(s.sizePressureCurve, isNull);
  });

  test('rotation random scale stays inert without the random bit', () async {
    // Real brushes park BrushRotationRandomScale at its default 100 while
    // never randomising, so reading it ungated would spin every tip.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      rotationEffector: 0x13, // pressure, no random
      rotationRandomScale: 100,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(s.angleJitter, 0.0);
  });

  test('🚨a SPRAY brush spins by its own pair of rotation columns', () async {
    // Measured on the user's real files (2026-09-10): the two brushes of
    // twenty with `BrushUseSpray = 1` PARK the plain pair — effector 3, no
    // random bit — and put the setting in `BrushRotationEffectorInSpray`,
    // which carries the same 0x80. `Sampled Brush 4 3` reads 69 there, and
    // reading only the plain pair imported it as a scatter brush whose
    // stamps all face the same way.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      rotationEffector: 0x03, // parked: no random
      rotationRandomScale: 100,
      rotationEffectorInSpray: 0x81, // random
      rotationRandomInSpray: 69,
      useSpray: 1,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(s.angleJitter, closeTo(0.69, 1e-9));
    // The premise: this really is the spray path.
    expect(s.scatterCount, 4);
  });

  test('⛔a spray brush with its IN-SPRAY pair parked does not borrow the '
      'plain one', () async {
    // ウェット水彩 is exactly this: spray on, in-spray randomness 0, and
    // `BrushRotationRandomScale` sitting at its default 100. Falling back to
    // the plain scale would spin a watercolour brush a full turn per dab.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      rotationEffector: 0xC3, // the random bit IS set on the plain pair
      rotationRandomScale: 100,
      rotationEffectorInSpray: 0x81,
      rotationRandomInSpray: 0,
      useSpray: 1,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(s.angleJitter, 0.0);
  });

  // 🔬검증/메인PC 2026-12-31, card
  // every-column-of-a-clip-studio-brush-is-measured-or-guessed, drawn: a
  // brush at 60 whose particles are at 0 lays them at 0, and at 30 at 30;
  // by 散布全体の向き at 60 and at 90. ↩️A particle was turned by the brush's.
  test('🚨a spray\'s particles are turned by 粒子の向き, clockwise, and by the '
      'brush\'s too where they go by the whole spread', () async {
    Future<(double, BrushTipRotationMode, String)> turned(
      double? particle, {
      int by = 0x03,
      int brushBy = 0x03,
      int sprays = 1,
    }) async {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        useSpray: sprays,
        sizeEffectorFlags: 0x00,
        rotation: 60,
        rotationEffector: brushBy,
        rotationInSpray: particle,
        rotationEffectorInSpray: by,
      );
      final result = await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      );
      final s = result.presets.first.settings;
      return (s.angleDegrees, s.rotationMode, noted(result).join());
    }

    const still = BrushTipRotationMode.fixed;
    const along = BrushTipRotationMode.direction;
    expect(await turned(0), (0.0, still, ''));
    expect(await turned(null), (0.0, still, ''));
    expect(await turned(30), (330.0, still, ''));
    expect(await turned(30, by: 0x43), (330.0, along, ''));
    expect(await turned(0, by: 0x103), (300.0, still, ''));
    expect(await turned(30, by: 0x103), (270.0, still, ''));
    expect(
      await turned(30, by: 0x103, brushBy: 0x43),
      (270.0, along, ''),
      reason: 'the spread turns by what turns the brush',
    );
    expect(await turned(30, sprays: 0), (300.0, still, ''));
    // By the spread's middle no brush of ours turns its stamps.
    final (_, _, told) = await turned(0, by: 0x203);
    expect(told, contains(' 散布中心に集中,'));
    expect((await turned(0, by: 0x203, sprays: 0)).$3, '');
  });

  test('🚨a spray lays 粒子サイズ over its size, not its size by it — where '
      'its bias has them, by its own 影響元', () async {
    Future<BrushSettings> sprayed(double particle, {int bias = 0}) async {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        useSpray: 1,
        spraySize: particle,
        sprayBias: bias,
        // The spread's own, which nothing here has a place for.
        sizeEffectorFlags: 0x20,
        spraySizeEffectorFlags: 0x10,
        spraySizeEffectorMinimum: 56,
      );
      return (await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      )).presets.first.settings;
    }

    final s = await sprayed(10, bias: -50);
    expect(s.size, 10);
    expect(s.scatterRadiusRatio * s.size, closeTo(25, 1e-9));
    expect(s.scatterCount, 4);
    expect(s.scatterBias, closeTo(-0.5, 1e-9));
    expect(s.spacing, closeTo(0.15, 1e-9), reason: 'of the particle');
    expect(s.sizePressureCurve, BrushPressureCurve.linearFrom(0.56));
    expect(
      s.shape.curveFor(BrushPressureTarget.size, BrushInputSource.tilt),
      isNull,
    );

    final fine = await sprayed(1);
    expect(fine.scatterRadiusRatio, closeTo(25, 1e-9), reason: 'past ten');
    expect(fine.scatterBias, 0, reason: 'evenly over it');
    // A file that says no particle of any size.
    expect((await sprayed(0)).size, 50);
  });

  test('🚨the second tip\'s way along the path reads its `Dual` columns as '
      'the first tip\'s `Brush` ones are read', () async {
    // 鉛筆's own: `DualInterval` 10, `DualThickness` 60 — and a spray, read
    // as the first tip's 散布 is.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      dualPng: await blackPng(10, 10),
      dualInterval: 40.0,
      dualThickness: 60,
      dualRotation: 90,
      dualRotationInSpray: 210,
      dualUseSpray: 1,
      dualSpraySize: 20.0,
      dualSprayDensity: 3,
      dualSprayBias: 50,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(s.dualSpacing, closeTo(0.4, 1e-9));
    expect(s.dualRoundness, closeTo(0.6, 1e-9));
    expect(s.dualAngleDegrees, closeTo(150, 1e-9)); // 210 clockwise
    // `DualSize` 30: thrown over it, a stamp of 20 to the first tip's 50.
    expect(s.dualMaskScale, closeTo(0.4, 1e-9));
    expect(s.dualScatterRadiusRatio, closeTo(0.75, 1e-9));
    expect(s.dualScatterCount, 3);
    expect(s.dualScatterBias, closeTo(0.5, 1e-9));
    // The first tip's columns are the first tip's alone.
    expect(s.spacing, closeTo(0.15, 1e-9));
    expect(s.roundness, closeTo(0.4, 1e-9));
  });

  test('a brush with no second tip keeps the second tip\'s parked columns '
      'out', () async {
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      dualInterval: 40.0,
      dualThickness: 60,
      dualUseSpray: 1,
      dualSpraySize: 150.0,
      dualSprayDensity: 3,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(s.dualMask, isNull);
    expect(s.shape.secondTip, isNull);
    expect(s.dualSpacing, const BrushShape().dualSpacing);
    expect(s.dualScatterCount, 1);
  });

  test('🚨a paper larger than the most kept is laid as large as it was '
      'drawn', () async {
    final grain = math.Random(1);
    final layers = await Directory.systemTemp.createTemp('sut_paper');
    deleteAfterSessionEnds(layers);
    final path = await buildFixture(
      tipPng: await blackPng(6, 4),
      textureMaterial: sutMaterialBytes({
        'catalog.zip': Uint8List(40),
        'data/material_0.layer': sutMaterialLayerBytes(
          layers,
          offscreens: [
            (
              attribute: offscreenAttributeBytes(
                width: 2048,
                height: 512,
                columns: 8,
                rows: 2,
                colourChannels: 0,
              ),
              blocks: blockRecordsBytes({
                // Grain, for the blocks not to deflate into the pages that
                // lie ciphered.
                for (var block = 0; block < 16; block += 1)
                  block: Uint8List.fromList(
                    List.generate(256 * 256, (_) => grain.nextInt(256)),
                  ),
              }),
            ),
          ],
        ),
        'thumbnail/thumbnail.png': Uint8List(30),
      }),
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );
    final s = result.presets.first.settings;
    final paper = s.textureMaskSource!;
    expect((paper.width, paper.height), (1024, 256));
    // 182% of a picture kept at half its size.
    expect(s.textureScale, closeTo(3.64, 1e-9));
  });

  test('imports the dual brush tip with a synced size ratio', () async {
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      dualPng: await blackPng(10, 10),
      dualSize: 250.0,
      syncDualBrushSize: 1,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(s.dualMask, isNotNull);
    expect(s.dualMask!.size, 10);
    // 🔬DualSize is in pixels synced or not: 50 drew 50 across under a
    // brush of 200 (검증/메인PC 2026-12-31, card
    // every-column-of-a-clip-studio-brush-is-measured-or-guessed). ↩️It was
    // read as a percentage of the brush's.
    expect(s.dualMaskScale, closeTo(5, 1e-9));
  });

  // 유저 2026-10-25 (board an-imported-pencil-drops-its-second-brush Q2):
  // 鉛筆 drawn with its dual tip at 通常 measures as the line without it.
  test('🚨a dual tip at 通常 comes in without it, and says so', () async {
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      dualPng: await blackPng(10, 10),
      dualCompositeMode: 0,
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(result.presets.first.settings.dualMask, isNull);
    expect(
      noted(result),
      [
        'Brush "테스트 브러시": dual brush tip at 通常 draws as no dual tip; '
            'imported without it.',
      ],
    );
  });

  test('a dual tip at any other mode comes in, by that mode', () async {
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      dualPng: await blackPng(10, 10),
      dualCompositeMode: 1,
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(noted(result), isEmpty);
    final s = result.presets.first.settings;
    expect(s.dualMask, isNotNull);
    expect(s.dualCompositeMode, SeparableBlendMode.darken);
  });

  // 🔬검증/메인PC 2026-12-31, card
  // every-column-of-a-clip-studio-brush-is-measured-or-guessed: one stamp of
  // the second tip at 30 lays 76 of 255. ↩️It was how hard the whole second
  // stroke bit (`dualDensity`).
  test('🚨the dual tip\'s stamps lay the FLOW its file gives them', () async {
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      dualPng: await blackPng(10, 10),
      dualFlow: 30,
      // ⚠️DIFFERENT FROM THE FLOW ON PURPOSE. The fixture's default dual size
      // is 30 too, so a first draft of this test passed with the decoder
      // reading `DualSize` — the mutation is what said so.
      dualSize: 80.0,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(s.dualFlow, closeTo(0.3, 1e-9));
    expect(s.dualDensity, 1, reason: 'the stroke of them bites whole');
    expect(s.dualMaskScale, closeTo(1.6, 1e-9), reason: 'not the same column');
  });

  test('its stamps are thinned by their gap, or not, by a column of its '
      'own', () async {
    for (final (stored, by) in [
      (0, BrushFlowBySpacing.whole),
      (1, BrushFlowBySpacing.scaled),
      (null, BrushFlowBySpacing.scaled),
    ]) {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        dualPng: await blackPng(10, 10),
        dualAdjustsFlow: stored,
      );
      sqlite3.open(path)
        ..execute(
          'UPDATE Variant SET BrushAdjustFlowByInterval = ?',
          [if (stored == 0) 1 else 0],
        )
        ..close();
      final s = (await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      )).presets.first.settings;
      expect(s.dualFlowBySpacing, by, reason: '$stored');
    }
  });

  test('its round nib softens by Clip Studio\'s own curve', () async {
    final path = await buildFixture(tipPng: await blackPng(4, 4));
    final presets = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets;
    expect(
      presets.map((preset) => preset.settings.falloff),
      everyElement(BrushTipFalloff.soft),
    );
  });

  test('⛔a brush with NO dual tip keeps the flow its file stores out', () async {
    // The same trap `DualSize` has: Clip Studio parks the dual knobs on
    // brushes that never enabled a second tip, so reading them ungated would
    // fade a brush that has nothing to fade.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      dualFlow: 30,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(s.dualMask, isNull, reason: 'fixture premise: no dual tip');
    expect(s.dualFlow, 1.0);
    expect(s.dualFlowBySpacing, BrushFlowBySpacing.evened);
  });

  test('unsynced dual size divides against the brush size', () async {
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      dualPng: await blackPng(10, 10),
      dualSize: 25.0, // absolute, against the fixture's 50px brush
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(s.dualMaskScale, closeTo(0.5, 1e-9));
  });

  test('dual ratio stays neutral when no dual tip arrived', () async {
    // Brushes that never enabled a dual tip still carry a stored DualSize.
    final path = await buildFixture(tipPng: await blackPng(4, 4));
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(s.dualMask, isNull);
    expect(s.dualMaskScale, 1.0);
  });

  test('the thickness effector random source squashes the tip', () async {
    // Clip Studio's thickness IS this engine's roundness, so its random
    // input source becomes a per-dab roundness jitter (Sampled Brush 4 3
    // in the user's library carries exactly this).
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      thicknessEffectorFlags: 0x80,
      thicknessEffectorMinimum: 8,
      thicknessEffectorRandomMinimum: 35,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(
      randomFloor(s, BrushPressureTarget.roundness),
      closeTo(0.35, 1e-9),
    );
  });

  test('the interval effector random source breaks up the beat', () async {
    // 水彩うろこ雲 in the user's library carries exactly this.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      intervalEffectorFlags: 0x80,
      intervalEffectorMinimum: 8,
      intervalEffectorRandomMinimum: 20,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(randomFloor(s, BrushPressureTarget.spacing), closeTo(0.2, 1e-9));
  });

  test('a non-normal composite mode travels with the brush', () async {
    // ウェット水彩 composites with 乗算, and Clip Studio files that on the
    // sub tool rather than the hand — so it travels with the brush.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      compositeMode: 2,
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(
      result.presets.first.settings.blendMode,
      BrushBlendMode.multiply,
    );
    expect(noted(result), isEmpty);
  });

  test('a normal composite mode imports as 通常', () async {
    // The rule both importers share: index 0 is a VALUE, not an absence —
    // the brush composites normally and says so.
    final path = await buildFixture(tipPng: await blackPng(4, 4));
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(result.presets.first.settings.blendMode, BrushBlendMode.color);
  });

  Future<void> expectMenuIndices(Map<int, BrushBlendMode> expected) async {
    for (final entry in expected.entries) {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        compositeMode: entry.key,
      );
      final result = await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      );
      expect(
        result.presets.first.settings.blendMode,
        entry.value,
        reason: 'menu index ${entry.key}',
      );
      expect(noted(result), isEmpty, reason: 'menu index ${entry.key}');
    }
  }

  test(
    'the composite mode index runs the whole 合成モード menu',
    () async {
      // `CompositeMode` is the index of Clip Studio's brush blend menu, which
      // is what puts 乗算 at 2 — the value real files carry.
      await expectMenuIndices(const {
        1: BrushBlendMode.darken,
        2: BrushBlendMode.multiply,
        3: BrushBlendMode.colorBurn,
        7: BrushBlendMode.lighten,
        8: BrushBlendMode.screen,
        9: BrushBlendMode.colorDodge,
        10: BrushBlendMode.glowDodge,
        12: BrushBlendMode.add,
        13: BrushBlendMode.glowAdd,
        14: BrushBlendMode.overlay,
        15: BrushBlendMode.softLight,
        16: BrushBlendMode.hardLight,
        17: BrushBlendMode.difference,
        18: BrushBlendMode.erase,
        19: BrushBlendMode.behind,
        27: BrushBlendMode.exclusion,
      });
    },
    // FOURTEEN fixtures where every sibling test builds one: each is a
    // real sqlite database plus PNG encode/decode, so this case does
    // 14× the file work at the same 30s default. A loaded Windows CI
    // runner crossed that line and timed out mid-loop (which then left
    // an open handle for the teardown above to trip on). The code is
    // not slow — the case is big, so it gets a budget that says so.
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'the menu\'s entries Photoshop shares import as themselves',
    () async {
      // brush-fidelity (유저 2026-10-17 Q3: 「13개 + 클튜의 발광 둘」) — the
      // thirteen beyond the first twelve. A table of its own rather than
      // more rows above: thirteen more fixtures in one case would cross
      // the budget the case above was given for fourteen.
      await expectMenuIndices(const {
        4: BrushBlendMode.linearBurn,
        6: BrushBlendMode.subtract,
        23: BrushBlendMode.vividLight,
        24: BrushBlendMode.linearLight,
        25: BrushBlendMode.pinLight,
        26: BrushBlendMode.hardMix,
        28: BrushBlendMode.darkerColor,
        29: BrushBlendMode.lighterColor,
        30: BrushBlendMode.divide,
        31: BrushBlendMode.hue,
        32: BrushBlendMode.saturation,
        33: BrushBlendMode.chroma,
        34: BrushBlendMode.luminosity,
      });
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test('a mode with no kernel yet warns by NAME, not by number', () async {
    // 透明度置換 is a real menu entry this engine cannot composite. Saying so
    // by name is what tells you which kernel a brush would need. ↩️This was
    // 除算 until the brush learned it (brush-fidelity).
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      compositeMode: 20,
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(result.presets.first.settings.blendMode, BrushBlendMode.color);
    expect(result.warnings.any((w) => w.contains('透明度置換')), isTrue);
  });

  test('the four アンチエイリアス buttons import as the four levels', () async {
    // 🚨MEASURED, one real brush per level (2026-09-09, the four files the
    // user supplied): G펜 3, 質感が残るように混ぜる 2, 鉛筆R 1, 水筆 0. G펜
    // ships from Clip Studio at 強, which is what fixes 3 = strongest; the
    // rest follow the control's own order.
    const expected = <int, BrushAntiAlias>{
      0: BrushAntiAlias.none, // なし
      1: BrushAntiAlias.low, // 弱
      2: BrushAntiAlias.medium, // 中
      3: BrushAntiAlias.high, // 強
    };
    for (final entry in expected.entries) {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        antiAlias: entry.key,
      );
      final result = await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      );
      expect(
        result.presets.first.settings.antiAlias,
        entry.value,
        reason: 'AntiAlias ${entry.key}',
      );
      expect(noted(result), isEmpty, reason: 'AntiAlias ${entry.key}');
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a file written before the column existed keeps the hard edge', () async {
    // 強 is our identity — the edge the engine already drew — so an older
    // file imports exactly as it did before this column was read.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      antiAlias: null,
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(result.presets.first.settings.antiAlias, BrushAntiAlias.high);
    expect(noted(result), isEmpty);
  });

  test('an anti-alias level outside the four warns rather than guessing', () async {
    // A fifth button would be a Clip Studio version we have not seen. Saying
    // the number beats silently drawing a different edge.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      antiAlias: 7,
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(result.presets.first.settings.antiAlias, BrushAntiAlias.high);
    expect(
      result.warnings.any((w) => w.contains('anti-aliasing level 7')),
      isTrue,
    );
  });

  group('紙質適用方法', () {
    Future<BrushImportResult> papered(int? mode, {bool paper = true}) async {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        texturePng: paper ? await blackPng(8, 8) : null,
        textureCompositeMode: mode,
      );
      return decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      );
    }

    BrushTextureMode modeOf(BrushImportResult result) =>
        result.presets.first.settings.textureMode;

    test('each of the menu\'s ten comes in as itself and says nothing — 高さ '
        'as Clip Studio\'s, not this app\'s own', () async {
      const menu = [
        BrushTextureMode.normal,
        BrushTextureMode.multiply,
        BrushTextureMode.subtract,
        BrushTextureMode.compare,
        BrushTextureMode.outline,
        BrushTextureMode.overlay,
        BrushTextureMode.colorDodge,
        BrushTextureMode.colorBurn,
        BrushTextureMode.hardMix,
        BrushTextureMode.clipHeight,
      ];
      for (final (at, mode) in menu.indexed) {
        final result = await papered(at);
        expect(modeOf(result), mode, reason: '$at');
        expect(noted(result), isEmpty, reason: '$at');
      }
    });

    test('a file without the column lays its paper as it drew', () async {
      final result = await papered(null);
      expect(modeOf(result), BrushTextureMode.multiply);
      expect(noted(result), isEmpty);
    });

    test('a mode past the menu comes in as 乗算 and says which', () async {
      final result = await papered(12);
      expect(modeOf(result), BrushTextureMode.multiply);
      expect(noted(result), [
        'Brush "테스트 브러시": paper texture at #12 has no equivalent yet; '
            'imported as 乗算.',
      ]);
    });

    test('a brush with no paper says nothing of how it would lay one', () async {
      expect(noted(await papered(2, paper: false)), isEmpty);
    });
  });

  test('⛔DualAntiAlias is a different column and does not drive this', () async {
    // All four real files park `DualAntiAlias` at 2 while their own
    // `AntiAlias` spans 0..3 — the shape of a value nobody set. A grep
    // without a leading space matches both and reads two values per file.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      antiAlias: 0,
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(result.presets.first.settings.antiAlias, BrushAntiAlias.none);
  });

  test("손떨림 보정 comes in as Clip Studio's own number, switched on "
      '(유저 2026-10-20 「수치를 클튜랑 맞추고싶어서」)', () async {
    const expected = <int, double>{0: 0, 4: 4, 100: 100};
    for (final entry in expected.entries) {
      final path = await buildFixture(
        tipPng: await blackPng(4, 4),
        flickerReduction: entry.key,
      );
      final result = await decodeSutBrushFile(
        File(path).readAsBytesSync(),
        sourceName: 'fixture',
      );
      expect(
        result.presets.first.settings.correction.stabilization,
        closeTo(entry.value, 1e-9),
        reason: 'FlickerReduction ${entry.key}',
      );
      expect(
        result.presets.first.settings.correction.steadies,
        isTrue,
        reason: "Clip Studio's 0 still steadies",
      );
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test("a brush whose file says nothing steadies as Clip Studio's 0 "
      '(F-418-Q6)', () async {
    final path = await buildFixture(tipPng: await blackPng(4, 4));
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );
    expect(result.presets, hasLength(2));
    for (final preset in result.presets) {
      expect(
        preset.settings.correction,
        const BrushCorrection(),
        reason: preset.name,
      );
    }
  });

  test('the rest of the 補正 group comes in, each column to its own part '
      '(F-418)', () async {
    Future<BrushCorrection> read(Future<String> fixture) async {
      final result = await decodeSutBrushFile(
        File(await fixture).readAsBytesSync(),
        sourceName: 'fixture',
      );
      return result.presets.first.settings.correction;
    }

    final tip = await blackPng(4, 4);
    expect(
      await read(
        buildFixture(
          tipPng: tip,
          sharpenCorner: 1,
          flickerReductionBySpeed: 1,
          flickerReductionBySpeedType: 2,
          useRevision: 1,
          revision: 37.5,
          revisionBySpeed: 0,
          revisionByViewScale: 1,
          revisionBezier: 0,
        ),
      ),
      const BrushCorrection(
        sharpenCorners: true,
        steadyingBySpeed: BrushSteadyingBySpeed.fast,
        postStrength: 37.5,
        postBySpeed: false,
      ),
    );
    expect(
      await read(
        buildFixture(
          tipPng: tip,
          sharpenCorner: 0,
          flickerReductionBySpeed: 1,
          flickerReductionBySpeedType: 1,
          useRevision: 1,
          revision: 12,
          revisionBySpeed: 1,
          revisionByViewScale: 0,
          revisionBezier: 1,
        ),
      ),
      const BrushCorrection(
        steadyingBySpeed: BrushSteadyingBySpeed.slow,
        postStrength: 12,
        postByViewScale: false,
        postBezier: true,
      ),
    );
    expect(
      await read(buildFixture(tipPng: tip, useRevision: 0, revision: 50)),
      const BrushCorrection(),
      reason: 'a 後補正 switched off takes nothing out, whatever it keeps',
    );
    expect(
      (await read(
        buildFixture(tipPng: tip, useRevision: 1, revision: 250),
      )).postStrength,
      BrushCorrection.maxPostStrength,
      reason: 'past the scale, it is the most there is',
    );
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('ground-colour mixing imports behind its gate', () async {
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      useWaterColor: 1,
      mixColor: 90,
      mixAlpha: 100,
      mixColorExtension: 30,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(s.mixesGroundColor, isTrue);
    expect(s.paintAmount, closeTo(0.9, 1e-9));
    expect(s.paintDensity, closeTo(1.0, 1e-9));
    expect(s.colorStretch, closeTo(0.3, 1e-9));
  });

  test('絵の具量 and 絵の具濃度 bring their own 影響元 (gouache card Q9)', () async {
    // Clip Studio's 불투명 수채 presses its 絵の具量 from 0; 진한 수채 its
    // 絵の具濃度 from 50.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      useWaterColor: 1,
      mixColorEffectorFlags: 0x10,
      mixColorEffectorMinimum: 0,
      mixAlphaEffectorFlags: 0x10,
      mixAlphaEffectorMinimum: 50,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(
      s.shape.curveFor(
        BrushPressureTarget.paintAmount,
        BrushInputSource.pressure,
      ),
      BrushPressureCurve.linearFrom(0.0),
    );
    expect(
      s.shape.curveFor(
        BrushPressureTarget.paintDensity,
        BrushInputSource.pressure,
      ),
      BrushPressureCurve.linearFrom(0.5),
    );
  });

  test('テクスチャ濃度 brings its own 影響元, as F-456\'s pencils press into the '
      'tooth (brush-readers-drop-settings-the-app-has)', () async {
    // 鉛筆R ticks 筆圧 on its テクスチャ濃度; it came in at a fixed density.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      textureDensityEffectorFlags: 0x10,
      textureDensityEffectorMinimum: 30,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(
      s.shape.curveFor(
        BrushPressureTarget.textureDensity,
        BrushInputSource.pressure,
      ),
      BrushPressureCurve.linearFrom(0.3),
    );
  });

  test('mixing knobs stay inert when the gate is off', () async {
    // Real brushes park mixing values with the gate off (鉛筆R sits at
    // 물감량 50 while never mixing), so the gate has to win.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      mixColor: 50,
      mixAlpha: 50,
      mixColorExtension: 10,
    );
    final s = (await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    )).presets.first.settings;

    expect(s.mixesGroundColor, isFalse);
  });

  test('size unit 2 stores tenths of a pixel', () async {
    // Confirmed against Clip Studio: 小さな雲 stores 15 and reads 150,
    // 水彩うろこ雲 stores 30 and reads 300, while unit-0 brushes match
    // their stored number exactly.
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      brushSizeUnit: 2,
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(result.presets.first.settings.size, 500.0);
    expect(noted(result), isEmpty);
  });

  test('an unrecognised size unit warns instead of mis-scaling', () async {
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      brushSizeUnit: 7,
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(result.presets.first.settings.size, 50.0);
    expect(result.warnings.any((w) => w.contains('unrecognised unit')), isTrue);
  });

  test('missing material degrades to a round tip with a warning', () async {
    final path = await buildFixture(
      tipPng: await blackPng(4, 4),
      includeMaterial: false,
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    expect(result.presets, hasLength(2));
    expect(result.presets.first.settings.tipMask, isNull);
    expect(
      result.warnings,
      contains(
        allOf(
          startsWith('Brush "'),
          endsWith('tip bitmap is not embedded; imported without it.'),
        ),
      ),
      reason: 'the warning names the brush and the part it came without',
    );
  });

  test('the read leaves this isolate: it goes on turning meanwhile', () async {
    // No material, so no tip decode gives a turn of its own.
    final path = await buildFixture(
      tipPng: await blackPng(2, 2),
      includeMaterial: false,
    );
    final bytes = File(path).readAsBytesSync();
    var turns = 0;
    final turning = Timer.periodic(Duration.zero, (_) => turns += 1);
    addTearDown(turning.cancel);

    await decodeSutBrushFile(bytes, sourceName: 'fixture');

    expect(turns, greaterThan(0));
  });

  test('rejects non-sqlite and non-brush files with clear errors', () async {
    // ⚠️Each by its own key: a refusal comes back across the worker, and
    // one that did not would still be a throw.
    Matcher refused(String key) => throwsA(
      isA<SutDecodeException>().having(
        (refusal) => refusal.reason.key,
        'its key',
        key,
      ),
    );
    await expectLater(
      () => decodeSutBrushFile(
        utf8.encode('not a database at all'),
        sourceName: 'bogus',
      ),
      refused('sutUnreadable'),
    );

    final empty = '${tempDirectory.path}/empty.sut';
    final database = sqlite3.open(empty);
    database.execute('CREATE TABLE Unrelated(a INTEGER)');
    database.close();
    await expectLater(
      () => decodeSutBrushFile(
        File(empty).readAsBytesSync(),
        sourceName: 'empty',
      ),
      refused('sutNoBrushData'),
    );
  });

  test('oversized tips are downscaled to the mask cap', () async {
    const side = maxBrushTipMaskSide;
    final path = await buildFixture(
      tipPng: await blackPng(side * 5 ~/ 4, side * 25 ~/ 64),
    );
    final result = await decodeSutBrushFile(
      File(path).readAsBytesSync(),
      sourceName: 'fixture',
    );

    final mask = result.presets.first.settings.tipMask!;
    expect(mask.size, side); // capped, padded square
    // The short side scales to 5/16 of it and centers vertically: rows well
    // above and below the band stay empty, the middle is full coverage.
    int at(int row) => mask.alpha[row * side + side ~/ 2];
    expect(at(side ~/ 2), 255);
    expect(at(side ~/ 12), 0);
    expect(at(side * 11 ~/ 12), 0);
  });
}
