// A brush drew its stamps nearer than its gap said, till a gap was laid as it
// is written (card a-stamps-gap-follows-the-pens-pace, 2026-12-30). Each
// takes the gap it had drawn at as what was saved before is read: a library,
// a brush pack, what the hand had set (-Q1, 유저 2027-01-02 「전의 모습을
// 지킨다」).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_flow_by_spacing.dart';
import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/models/brush_preset_id.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/services/brush_dab_interpolator.dart';
import 'package:anicel/src/services/brush_hand_overlay.dart';
import 'package:anicel/src/services/brush_pack_file.dart';
import 'package:anicel/src/services/brush_preset_defaults.dart';
import 'package:anicel/src/services/brush_preset_file_service.dart';
import 'package:anicel/src/services/brush_stamps_where_they_stood.dart';

import '../helpers/dabs_laid_along.dart';
import '../helpers/temp_dir.dart';

void main() {
  late Directory room;
  late BrushPresetFileService service;

  setUp(() {
    room = Directory.systemTemp.createTempSync('gaps');
    service = BrushPresetFileService(filePath: '${room.path}/library.json');
  });
  tearDown(() => deleteTempQuietly(room));

  /// [builtIn] with the gaps it was first given.
  BrushSettings asFirstGiven(BrushPreset builtIn) {
    final given = gapsAsFirstGiven[builtIn.id.value];
    return builtIn.settings.copyWith(
      spacing: given?.spacing,
      dualSpacing: given?.dualSpacing,
    );
  }

  BrushPreset builtIn(String id) =>
      defaultBrushPresets.firstWhere((preset) => preset.id.value == id);

  BrushPreset mine(BrushSettings settings, {String id = 'mine'}) =>
      BrushPreset(id: BrushPresetId(id), name: id, settings: settings);

  /// [presets] as a build from before wrote them down — one that had drawn in
  /// the built-ins' gaps alone said it [hadDrawnInTheBuiltIns].
  Future<void> savedBefore(
    List<BrushPreset> presets, {
    bool hadDrawnInTheBuiltIns = false,
  }) async {
    await service.save((groups: defaultBrushGroups, presets: presets));
    final file = File(service.filePath);
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(json.remove('stampsStandAtTheGap'), isTrue);
    if (hadDrawnInTheBuiltIns) {
      json['gapsLaidAsWritten'] = true;
    }
    file.writeAsStringSync(jsonEncode(json));
  }

  final tips = {
    for (final (:mask, name: _) in brushTipMasksIn(defaultBrushPresets))
      mask.id: mask,
  };
  Future<Map<String, BrushSettings>> read() async => {
    for (final preset in (await service.loadOrDefaults(
      resolveTip: (id) => tips[id],
    )).presets)
      preset.id.value: preset.settings,
  };

  test('every built-in laid farther than a tenth of its size has the gap it '
      'was given kept, and draws nearer now', () {
    for (final preset in defaultBrushPresets) {
      final settings = preset.settings;
      final given = gapsAsFirstGiven[preset.id.value];
      final wide = settings.spacing > 0.1;
      final secondWide =
          settings.shape.dualMask != null && settings.shape.dualSpacing > 0.1;
      expect(given?.spacing != null, wide, reason: preset.name);
      expect(given?.dualSpacing != null, secondWide, reason: preset.name);
      if (given?.spacing case final before?) {
        expect(settings.spacing, lessThan(before), reason: preset.name);
      }
      if (given?.dualSpacing case final before?) {
        expect(settings.dualSpacing, lessThan(before), reason: preset.name);
      }
    }
    expect(
      defaultBrushPresets.map((preset) => preset.id.value),
      containsAll(gapsAsFirstGiven.keys),
    );
  });

  test('🚨a library saved before draws its built-ins as it did, whatever else '
      'was changed on them', () async {
    await savedBefore([
      for (final preset in defaultBrushPresets)
        preset.copyWith(
          settings: asFirstGiven(preset).copyWith(size: 77, flow: 0.31),
        ),
    ]);
    final settings = await read();
    for (final preset in defaultBrushPresets) {
      final loaded = settings[preset.id.value]!;
      expect(loaded.spacing, preset.settings.spacing, reason: preset.name);
      expect(
        loaded.dualSpacing,
        preset.settings.dualSpacing,
        reason: preset.name,
      );
      expect(loaded.size, 77);
      expect(loaded.flow, 0.31);
    }
  });

  test('🚨a gap somebody set, and every brush they made or brought in, stand '
      'where they stood too', () async {
    final chalk = builtIn('builtin-chalk-preset');
    final charcoal = builtIn('builtin-charcoal');
    await savedBefore([
      chalk.copyWith(settings: chalk.settings.copyWith(spacing: 0.3)),
      charcoal.copyWith(
        settings: charcoal.settings.copyWith(spacing: 0.12, dualSpacing: 0.8),
      ),
      mine(BrushSettings(size: 48, spacing: 0.25)),
      mine(BrushSettings(size: 48, spacing: 0.5), id: 'wider'),
    ]);
    final settings = await read();
    expect(
      settings['builtin-chalk-preset']!.spacing,
      inInclusiveRange(0.2, 0.24),
    );
    expect(
      settings['builtin-charcoal']!.spacing,
      charcoal.settings.spacing,
    );
    expect(
      settings['builtin-charcoal']!.dualSpacing,
      inInclusiveRange(0.4, 0.5),
    );
    expect(settings['mine']!.spacing, inInclusiveRange(0.14, 0.17));
    expect(settings['wider']!.spacing, inInclusiveRange(0.26, 0.3));
  });

  test('a gap its stamps were never nearer than stays: one that lays its '
      'share of a stamp', () async {
    await savedBefore([
      mine(BrushSettings(size: 48, spacing: 0.1)),
      mine(BrushSettings(size: 48, spacing: 0.02), id: 'fine'),
      mine(
        BrushSettings(
          size: 48,
          spacing: 0.08,
          flowBySpacing: BrushFlowBySpacing.whole,
        ),
        id: 'whole',
      ),
    ]);
    final settings = await read();
    expect(settings['mine']!.spacing, 0.1);
    expect(settings['fine']!.spacing, 0.02);
    // Each of this one's lays whole however near, so it was darker as well.
    expect(settings['whole']!.spacing, lessThan(0.07));
  });

  test('🚨a library a build between saved has its other brushes drawn in, '
      'and none twice', () async {
    await savedBefore(
      [
        ...defaultBrushPresets,
        mine(BrushSettings(size: 48, spacing: 0.25)),
        mine(
          BrushSettings(
            size: 48,
            spacing: 0.25,
            leastGap: 1,
            flowBySpacing: BrushFlowBySpacing.scaled,
          ),
          id: 'brought in since',
        ),
      ],
      hadDrawnInTheBuiltIns: true,
    );
    final settings = await read();
    for (final preset in defaultBrushPresets) {
      expect(
        settings[preset.id.value]!.toJson(withMasks: false),
        preset.settings.toJson(withMasks: false),
        reason: preset.name,
      );
    }
    expect(settings['mine']!.spacing, inInclusiveRange(0.14, 0.17));
    expect(settings['brought in since']!.spacing, 0.25);
  });

  test('🚨once: saved and read again, and again, each gap stays', () async {
    await savedBefore([mine(BrushSettings(size: 48, spacing: 0.5))]);
    final once = (await read())['mine']!.spacing;
    expect(once, lessThan(0.5), reason: '⛔premise');
    for (var again = 0; again < 2; again += 1) {
      await service.save(await service.loadOrDefaults());
      expect((await read())['mine']!.spacing, once);
    }
  });

  test('🚨a brush pack handed out before is read so, and one written now as '
      'it is', () {
    final brush = mine(BrushSettings(size: 48, spacing: 0.25));
    final hand = brush.settings.copyWith(size: 96, spacing: 0.5);
    final written = encodeBrushPack(
      BrushPack(
        presets: [brush],
        handSettings: {
          'mine': brushHandOverlay(
            file: brush.settings,
            hand: hand,
            byName: (_) => false,
          ),
        },
      ),
    );
    BrushPreset handedOn(String source) =>
        brushesAsHanded(decodeBrushPack(source)).single;
    expect(handedOn(written).settings.spacing, 0.5);
    expect(decodeBrushPack(written).presets.single.settings.spacing, 0.25);

    final before = jsonDecode(written) as Map<String, dynamic>;
    expect(before.remove('stampsStandAtTheGap'), isTrue);
    final held = (before['handSettings'] as Map<String, dynamic>)['mine'];
    expect((held as Map).remove('stampsStandAtTheGap'), isTrue);
    final source = jsonEncode(before);
    expect(
      decodeBrushPack(source).presets.single.settings.spacing,
      inInclusiveRange(0.14, 0.17),
    );
    // At the size the hand held it at.
    expect(
      handedOn(source).settings.spacing,
      gapItsStampsStoodAt(hand.shape, 96),
    );
  });

  test('🚨a gap the hand set before stands where it stood, and one it sets '
      'now as it is set', () {
    final file = BrushSettings(size: 48, spacing: 0.1);
    final overlay = brushHandOverlay(
      file: file,
      hand: file.copyWith(spacing: 0.5, size: 20),
      byName: (_) => true,
    );
    expect(brushSettingsUnderHand(file, overlay).spacing, 0.5);

    final before = {...overlay}..remove('stampsStandAtTheGap');
    expect(before, {'spacing': 0.5, 'size': 20.0});
    final read = brushSettingsUnderHand(file, before);
    expect(read.size, 20);
    expect(read.spacing, inInclusiveRange(0.27, 0.36));
    // A hand that set no gap leaves the file's.
    expect(
      brushSettingsUnderHand(file.copyWith(spacing: 0.5), {'size': 20.0})
          .spacing,
      0.5,
    );
  });

  // What 1.0.1 laid of a line: each move of the pen in even steps that end
  // at it.
  List<BrushDab> laidBefore(BrushShape shape, List<BrushDab> readings) {
    final laid = BrushDabInterpolator.of(shape);
    final dabs = [readings.first];
    for (final next in readings.skip(1)) {
      final from = dabs.last;
      final spacing = laid.spacingForBrushSize(next.size, shape.spacing);
      final distance = from.center.distanceTo(next.center);
      if (distance < spacing) {
        continue;
      }
      final stride = laid.strideForBrushSize(next.size, spacing);
      final steps = math.max(1, (distance / stride).ceil());
      for (var step = 1; step <= steps; step += 1) {
        dabs.add(
          next.copyWith(
            center: CanvasPoint.lerp(from.center, next.center, step / steps),
            sequence: dabs.length,
            pathStep: distance / steps,
          ),
        );
      }
    }
    return dabs;
  }

  /// The alpha [dabs] leave on an empty cel, added up.
  int inkOf(List<BrushDab> dabs) {
    final surface = materializeBrushDabSequenceOnBitmapSurface(
      surface: BitmapSurface(
        canvasSize: const CanvasSize(width: 560, height: 128),
        tileSize: 128,
      ),
      sequence: BrushDabSequence(dabs, 1),
    ).surface;
    var ink = 0;
    for (final coord in surface.tiles.keys) {
      final pixels = surface.tileAt(coord)!.pixels;
      for (var at = 3; at < pixels.length; at += 4) {
        ink += pixels[at];
      }
    }
    return ink;
  }

  test('🎯a line drawn with a brush read so lays the ink it did, slow or '
      'quick', () {
    for (final gap in const [0.25, 0.5]) {
      final before = BrushSettings(
        size: 48,
        hardness: 0.5,
        flow: 0.4,
        spacing: gap,
      );
      final now = stampsWhereTheyStood(before);
      // None a whole share of the gap: a pen's never is.
      for (final pace in const [1.03, 5.3, 28.7]) {
        final readings = [
          for (var x = 40.0; x <= 520; x += pace)
            BrushDab(
              center: CanvasPoint(x: x, y: 64),
              color: 0xFF000000,
              size: 48,
              opacity: 1,
              flow: 0.4,
              hardness: 0.5,
              pressure: 1,
              sequence: 0,
            ),
        ];
        int inkNow(BrushSettings settings) => inkOf(
          dabsLaidAlong(
            readings,
            interpolator: BrushDabInterpolator.of(settings.shape),
            spacingRatio: settings.spacing,
          ),
        );
        final did = inkOf(laidBefore(before.shape, readings));
        final why = 'a gap of $gap, a reading every $pace px';
        printOnFailure('$why: ${inkNow(before) / did} as written');
        expect(inkNow(now) / did, closeTo(1, 0.14), reason: why);
      }
    }
  });

  test('once: in a library saved since, the number it was given first is '
      'somebody\'s', () async {
    final chalk = builtIn('builtin-chalk-preset');
    await savedBefore([chalk.copyWith(settings: asFirstGiven(chalk))]);
    final once = await service.loadOrDefaults();
    await service.save(once);
    expect(
      (await read())['builtin-chalk-preset']!.spacing,
      chalk.settings.spacing,
    );
    await service.save((
      groups: once.groups,
      presets: [chalk.copyWith(settings: asFirstGiven(chalk))],
    ));
    expect((await read())['builtin-chalk-preset']!.spacing, 0.2);
  });

  test('what the hand set on a brush lies over the gap it draws at now — a '
      'gap of its own stays', () {
    final chalk = builtIn('builtin-chalk-preset');
    final before = asFirstGiven(chalk);
    BrushSettings now(BrushSettings hand) => brushSettingsUnderHand(
      chalk.settings,
      brushHandOverlay(file: before, hand: hand, byName: (_) => true),
    );
    final resized = now(before.copyWith(size: 51));
    expect(resized.size, 51);
    expect(resized.spacing, chalk.settings.spacing);
    expect(now(before.copyWith(spacing: 0.4)).spacing, 0.4);
  });
}
