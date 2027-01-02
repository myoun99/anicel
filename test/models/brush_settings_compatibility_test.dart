import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/brush_settings.dart';

void main() {
  group('BrushSettings compatibility', () {
    test('BrushSettings serializes its newer fields', () {
      final brushJson = BrushSettings(
        color: 0xFF123456,
        size: 8,
        opacity: 0.7,
        flow: 0.6,
        hardness: 0.5,
        spacing: 0.25,
        sizePressureCurve: BrushPressureCurve.linearFrom(0.2),
        opacityPressureCurve: BrushPressureCurve.identity(),
      ).toJson();

      expect(brushJson['flow'], 0.6);
      expect(brushJson['hardness'], 0.5);
      expect(brushJson['spacing'], 0.25);
      // A floor is Clip Studio's 最小値, kept apart from the shape (F-176-Q2).
      expect(brushJson['sizePressureCurve'], {
        'points': [0.0, 0.0, 1.0, 1.0],
        'minimum': 0.2,
      });
      expect(brushJson['opacityPressureCurve'], [0.0, 0.0, 1.0, 1.0]);
    });

    test('BrushSettings reads the three fields the first settings had', () {
      final settings = BrushSettings.fromJson(const {
        'color': 0xFFFFFFFF,
        'size': 6,
        'opacity': 0.5,
      });

      expect(
        settings,
        BrushSettings(color: 0xFFFFFFFF, size: 6, opacity: 0.5),
      );
      expect(settings.flow, 1.0);
    });

    // Till 2027-01-01 a brush of no 물감량 laid none of its own colour
    // whatever its 물감 농도; the density says so since, as in Clip Studio.
    test('🚨a brush of no paint saved before it could lay its own colour '
        'still lays none; one saved since keeps its density', () {
      final unloaded = BrushSettings(
        mixesGroundColor: true,
        paintAmount: 0,
        paintDensity: 0.9,
      );
      final json = unloaded.toJson();
      expect(BrushSettings.fromJson(json), unloaded);

      final before = {...json}..remove('paintsUnloaded');
      expect(before.length, json.length - 1);
      expect(
        BrushSettings.fromJson(before),
        unloaded.copyWith(paintDensity: 0),
      );

      for (final (amount, density) in [(0.5, 0.9), (0.0, 0.0)]) {
        final other = unloaded.copyWith(
          paintAmount: amount,
          paintDensity: density,
        );
        expect(other.toJson(), isNot(contains('paintsUnloaded')));
        expect(BrushSettings.fromJson(other.toJson()), other);
      }
    });
  });
}
