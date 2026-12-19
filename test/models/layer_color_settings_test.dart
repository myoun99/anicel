import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_color_settings.dart';

import '../helpers/json_round_trip.dart';

/// The colours a row is first shown in (a-row-shows-in-one-colour), kept as
/// CLIP STUDIO keeps its レイヤーカラー saved as the default.
void main() {
  test('what was saved reads back as it was saved — and as a colour shown', () {
    expectJsonRoundTrip(
      const LayerColorSettings(
        first: LayerColor(main: 0xFFFF0000, sub: 0xFF00FF00),
      ),
      LayerColorSettings.fromJson,
    );
    expect(
      LayerColorSettings.fromJson(
        const LayerColor(main: 0xFFFF0000, isOn: false).toJson(),
      ).first,
      const LayerColor(main: 0xFFFF0000),
    );
  });

  test('a file that says no colour reads as the default — CLIP STUDIO\'s '
      'blue over white', () {
    expect(LayerColorSettings.fromJson({}), const LayerColorSettings());
    expect(
      const LayerColorSettings().first,
      const LayerColor(main: 0xFF3E8CEC, sub: 0xFFFFFFFF),
    );
  });
}
