import 'dart:convert';

import 'package:anicel/src/models/fx_plugin_description.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/make_fx_sdk.dart';
import '../helpers/dart_sources.dart';

/// tool/make_fx_sdk.dart: the SDK zip as a maker unpacks it — under one
/// folder named for the spec, the README and the two crates the SDK
/// publishes whole, each MIT in a LICENSE of its own, and nothing else of
/// the engine (관제 2026-12-02 05:4x: where the published part ends is a
/// file, and a pin holds it). The command's path to fx_wgsl holds in it.
void main() {
  // What git tracks under a folder, as the walk finds it: a test starts no
  // process (tests_do_not_race_the_code_test).
  List<String> listed(String folder) => [
    for (final file in filesUnder(folder)) file.path.replaceAll(r'\', '/'),
  ];
  final files = sdkFiles(listed);
  final name = sdkName(FxPluginDescription.specVersion);
  final entries = {
    for (final file in ZipDecoder().decodeBytes(sdkZip(files).bytes).files)
      if (file.isFile) file.name: file.readBytes(),
  };
  String said(String path) => utf8.decode(entries['$name/$path']!);

  test('the zip is named for the spec the app reads, and holds the SDK '
      'as it lies', () {
    expect(sdkZip(files).name, '$name.zip');
    expect(entries.keys.toSet(), {
      for (final path in files.keys) '$name/$path',
    });
    for (final MapEntry(key: path, value: bytes) in files.entries) {
      expect(entries['$name/$path'], bytes, reason: path);
    }
  });

  test('⛔nothing but the README and the two MIT crates', () {
    expect(
      {for (final path in files.keys) path.split('/').first},
      {'README.md', 'fx_wgsl', 'anicel_fx'},
    );
    for (final crate in ['fx_wgsl', 'anicel_fx']) {
      expect(said('$crate/LICENSE'), startsWith('MIT License'));
      expect(
        said('$crate/Cargo.toml'),
        matches(RegExp(r'^license = "MIT"\r?$', multiLine: true)),
        reason: crate,
      );
    }
    expect(said('anicel_fx/LICENSE'), said('fx_wgsl/LICENSE'));
  });

  test('the command builds against the fx_wgsl beside it', () {
    final path = RegExp(
      r'^fx_wgsl = \{ path = "([^"]+)" \}',
      multiLine: true,
    ).firstMatch(said('anicel_fx/Cargo.toml'))![1]!;
    final named = Uri.parse('$name/anicel_fx/').resolve('$path/Cargo.toml');
    expect(entries.keys, contains(named.path));
  });

  test('the spec is the one every example says', () {
    List<int> spec(int number) => utf8.encode('{"spec": $number}');
    expect(
      specOf({
        '$sdkExamples/a/plugin.json': spec(3),
        '$sdkExamples/b/plugin.json': spec(3),
      }),
      3,
    );
    expect(
      () => specOf({
        '$sdkExamples/a/plugin.json': spec(3),
        '$sdkExamples/b/plugin.json': spec(4),
      }),
      throwsStateError,
    );
    expect(() => specOf({'README.md': [1]}), throwsStateError);
  });
}
