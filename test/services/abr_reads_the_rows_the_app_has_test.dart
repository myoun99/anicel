import 'dart:typed_data';

import 'package:anicel/src/models/brush_input_source.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/models/brush_texture_mode.dart';
import 'package:anicel/src/services/abr/abr_decoder.dart';
import 'package:flutter_test/flutter_test.dart';

import 'abr_test_builder.dart';

/// brush-readers-drop-settings-the-app-has (12-12): a Photoshop brush's
/// settings this app has a row for are read onto that row — none dropped
/// without a word. Each brush here is written from just the keys its test
/// is about.
typedef _Item = void Function(AbrBytes desc);

_Item _flag(String key, bool on) => (desc) {
  desc.key(key);
  desc.asciiChars('bool');
  desc.u8(on ? 1 : 0);
};

_Item _percent(String key, double value) => (desc) {
  desc.key(key);
  desc.untf('#Prc', value);
};

_Item _dynamics(
  String key, {
  required int control,
  double jitter = 0,
  double? minimum,
}) => (desc) => writeBrVr(
  desc,
  key,
  control: control,
  jitterPercent: jitter,
  minimumPercent: minimum,
);

_Item _textureMode(String mode) => (desc) {
  desc.key('textureBlendMode');
  desc.asciiChars('enum');
  desc.key('BlnM');
  desc.key(mode);
};

/// The paper every textured brush here names, embedded in the file.
final _paper = <_Item>[
  _flag('useTexture', true),
  (desc) {
    desc.key('Txtr');
    desc.asciiChars('Objc');
    desc.unicode('');
    desc.key('Ptrn');
    desc.i32(2);
    desc.key('Nm  ');
    desc.text('paper');
    desc.key('Idnt');
    desc.text('paper-uuid');
  },
  _percent('textureDepth', 80),
];

/// One computed round brush written from [items].
Future<({BrushSettings settings, List<String> warnings})> _read(
  List<_Item> items,
) async {
  final desc = AbrBytes();
  desc.i32(16);
  desc.unicode('');
  desc.key('null');
  desc.i32(1);
  desc.key('Brsh');
  desc.asciiChars('VlLs');
  desc.i32(1);
  desc.asciiChars('Objc');
  desc.unicode('');
  desc.key('null');
  desc.i32(items.length + 2);
  desc.key('Nm  ');
  desc.text('Probe');
  for (final item in items) {
    item(desc);
  }
  desc.key('Brsh');
  desc.asciiChars('Objc');
  desc.unicode('');
  desc.key('computedBrush');
  desc.i32(1);
  desc.key('Dmtr');
  desc.untf('#Pxl', 20);

  final patt = AbrBytes();
  writePatternRecord(
    patt,
    name: 'paper',
    id: 'paper-uuid',
    width: 4,
    height: 4,
    plane: (_) => List<int>.filled(16, 90),
  );
  final file = AbrBytes();
  file.i16(6);
  file.i16(2);
  write8bimSection(file, 'patt', patt.bytes);
  write8bimSection(file, 'desc', desc.bytes);
  final result = await decodeAbrBrushFile(
    Uint8List.fromList(file.bytes),
    sourceName: 'fixture',
  );
  return (
    settings: result.presets.single.settings,
    warnings: result.warnings,
  );
}

BrushPressureCurve? _row(
  BrushSettings settings,
  BrushPressureTarget target,
  BrushInputSource source,
) => settings.shape.curveFor(target, source);

void main() {
  test('the opacity and flow minimums are their pressure rows\' left ends, '
      'as the minimum diameter is size\'s', () async {
    // gouache's opacity floors run 51-100%; they came in from 0%.
    final (:settings, :warnings) = await _read([
      _flag('usePaintDynamics', true),
      _dynamics('opVr', control: 2, minimum: 63),
      _dynamics('prVr', control: 2, minimum: 25),
    ]);
    expect(settings.opacityPressureCurve, BrushPressureCurve.linearFrom(0.63));
    expect(settings.flowPressureCurve, BrushPressureCurve.linearFrom(0.25));
    expect(warnings, isEmpty);
  });

  test('the roundness dynamics drive the roundness rows, floored by the '
      'minimum roundness — the jitter too', () async {
    final (:settings, :warnings) = await _read([
      _flag('useTipDynamics', true),
      _percent('minimumRoundness', 25),
      _dynamics('roundnessDynamics', control: 2, jitter: 100),
    ]);
    expect(
      _row(settings, BrushPressureTarget.roundness, BrushInputSource.pressure),
      BrushPressureCurve.linearFrom(0.25),
    );
    expect(
      _row(
        settings,
        BrushPressureTarget.roundness,
        BrushInputSource.random,
      )!.minimum,
      closeTo(0.25, 1e-9),
      reason: 'a full jitter reaches the minimum roundness, not a sliver',
    );
    expect(warnings, isEmpty);
  });

  test('the minimum diameter floors the size jitter as it floors the '
      'pressure', () async {
    final (:settings, warnings: _) = await _read([
      _flag('useTipDynamics', true),
      _percent('minimumDiameter', 80),
      _dynamics('szVr', control: 0, jitter: 50),
    ]);
    expect(
      _row(settings, BrushPressureTarget.size, BrushInputSource.random)!
          .minimum,
      closeTo(0.8, 1e-9),
    );
    expect(settings.sizePressureCurve, isNull, reason: 'control off');
  });

  group('the texture\'s Mode', () {
    test('a Mode Clip Studio names too is read as its own', () async {
      const alike = {
        'Drkn': BrushTextureMode.compare,
        'Ovrl': BrushTextureMode.overlay,
        'CDdg': BrushTextureMode.colorDodge,
        'CBrn': BrushTextureMode.colorBurn,
        'hardMix': BrushTextureMode.hardMix,
      };
      for (final MapEntry(key: name, value: mode) in alike.entries) {
        final (:settings, :warnings) = await _read([
          ..._paper,
          _textureMode(name),
        ]);
        expect(settings.textureMode, mode, reason: name);
        expect(warnings, isEmpty, reason: name);
      }
    });

    // 🔜brush-fidelity-Q8: Photoshop's own samples take the words out, or
    // turn the paper round.
    test('Subtract and Height are too, and say they are not yet compared '
        'with Photoshop', () async {
      for (final (name, said, mode) in const [
        ('Sbtr', 'Subtract', BrushTextureMode.subtract),
        ('Hght', 'Height', BrushTextureMode.clipHeight),
      ]) {
        final (:settings, :warnings) = await _read([
          ..._paper,
          _textureMode(name),
        ]);
        expect(settings.textureMode, mode, reason: name);
        expect(warnings.single, contains('at $said is laid as Clip Studio'));
      }
    });

    test('Multiply, or no Mode at all, multiplies in silence', () async {
      for (final items in [
        [..._paper, _textureMode('Mltp')],
        _paper,
      ]) {
        final (:settings, :warnings) = await _read(items);
        expect(settings.textureMode, BrushTextureMode.multiply);
        expect(warnings, isEmpty);
      }
    });

    test('a Mode this app has not got multiplies, saying which', () async {
      final (:settings, :warnings) = await _read([
        ..._paper,
        _textureMode('linearHeight'),
      ]);
      expect(settings.textureMode, BrushTextureMode.multiply);
      expect(warnings.single, contains('Linear Height'));
    });
  });

  test('the depth dynamics drive the texture density rows from the minimum '
      'depth — under Texture Each Tip only, as in Photoshop', () async {
    List<_Item> depth({required bool eachTip}) => [
      ..._paper,
      _flag('TxtC', eachTip),
      _percent('minimumDepth', 40),
      _dynamics('textureDepthDynamics', control: 2, jitter: 30),
    ];
    final each = (await _read(depth(eachTip: true))).settings;
    expect(
      _row(each, BrushPressureTarget.textureDensity, BrushInputSource.pressure),
      BrushPressureCurve.linearFrom(0.4),
    );
    expect(
      _row(
        each,
        BrushPressureTarget.textureDensity,
        BrushInputSource.random,
      )!.minimum,
      closeTo(0.7, 1e-9),
    );
    final whole = (await _read(depth(eachTip: false))).settings;
    for (final source in BrushInputSource.values) {
      expect(
        _row(whole, BrushPressureTarget.textureDensity, source),
        isNull,
      );
    }
  });

  test('🗣️a setting on the pen\'s tilt runs from itself upright down to its '
      'minimum laid flat — size alone says it is stretched instead', () async {
    final (:settings, :warnings) = await _read([
      _flag('useTipDynamics', true),
      _percent('tiltScale', 200),
      _dynamics('szVr', control: 3),
      _flag('usePaintDynamics', true),
      _dynamics('prVr', control: 3, minimum: 20),
    ]);
    // 유저 실기 12-12 (Q1): 「눕힐수록 옅어졌었어」 — the app's 傾き is the lean.
    final flow = _row(
      settings,
      BrushPressureTarget.flow,
      BrushInputSource.tilt,
    )!;
    expect(
      (flow.evaluate(0.0), flow.evaluate(1.0)),
      (1.0, 0.2),
      reason: 'upright the flow it is set to, laid flat its minimum',
    );
    expect(
      _row(settings, BrushPressureTarget.flow, BrushInputSource.pressure),
      isNull,
    );
    for (final source in BrushInputSource.values) {
      expect(_row(settings, BrushPressureTarget.size, source), isNull);
    }
    expect(warnings, [
      // 🗣️유저 실기 12-12: Photoshop stretches the tip as the pen leans.
      allOf(contains('size follows pen tilt'), contains('Tilt Scale 200%')),
    ]);
  });
}
