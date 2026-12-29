import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/models/effect_parameter_spec.dart';
import 'package:anicel/src/models/fx_plugin_description.dart';
import 'package:anicel/src/services/fx_plugins/fx_plugin_bundle.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fx_plugin_file.dart';

/// The fx SDK's examples as the app reads them (fx-plugin-sdk-publish ㉢):
/// each one says a whole description of the spec the app speaks, and the
/// Shadow the SDK's `anicel-fx pack` made — held to the example byte for
/// byte by the engine's test, at the tag it takes (kernels/plugin/
/// sdk_copy_tests.rs) — opens as that example. The command reads no
/// description itself: the app's law is the one law (anicel_fx's lib.rs,
/// in the SDK, says why).
void main() {
  test('every example says a whole description of the spec the app '
      'speaks', () {
    final folders =
        Directory(fxPluginExamples).listSync().whereType<Directory>().toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    final names = [
      for (final folder in folders)
        folder.uri.pathSegments.lastWhere((segment) => segment.isNotEmpty),
    ];
    expect(names, [
      'blink',
      'blur',
      'invert',
      'iris',
      'layer',
      'ripple',
      'shadow',
      'shared_blur',
    ]);
    for (final (index, folder) in folders.indexed) {
      final said = File(
        '${folder.path}/$fxPluginDescriptionEntry',
      ).readAsStringSync();
      final read = FxPluginDescription.fromJson(jsonDecode(said));
      expect(read?.id, 'com.example.${names[index]}', reason: said);
      expect(read?.unreadWords, isEmpty, reason: said);
    }
  });

  test('Iris says every kind of value the app reads — a point, a menu, an '
      'angle and a checkbox among them (fx-plugin-sdk-fixes-before-release '
      '④)', () {
    final said = File(
      '$fxPluginExamples/iris/$fxPluginDescriptionEntry',
    ).readAsStringSync();
    final specs = FxPluginDescription.fromJson(jsonDecode(said))!.parameters;
    expect(
      [for (final spec in specs) (spec.id, spec.unit)],
      [
        ('center', EffectParameterUnit.point),
        ('radius', EffectParameterUnit.number),
        ('shape', EffectParameterUnit.choice),
        ('rotation', EffectParameterUnit.degrees),
        ('outside', EffectParameterUnit.color),
        ('through', EffectParameterUnit.layer),
        ('inverted', EffectParameterUnit.flag),
      ],
    );
    expect(
      [for (final choice in specs[2].choices) choice.label],
      ['Circle', 'Square', 'Diamond'],
    );
    expect(
      (specs[3].minimum, specs[3].maximum, specs[6].defaultValue),
      (-360, 360, 0),
    );
  });

  test('the Shadow the command packed opens as its example', () {
    final bundle = readFxPluginBundle(
      File('test/fixtures/fx/shadow.anifx').readAsBytesSync(),
    ).bundle!;
    expect(bundle.source, fxPluginExample('shadow'));
    expect(bundle.description.name, 'Shadow');
    expect(
      [for (final spec in bundle.description.parameters) spec.label],
      ['Offset X', 'Offset Y', 'Color'],
    );
  });
}
