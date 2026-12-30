import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/models/fx_plugin_description.dart';
import 'package:anicel/src/services/fx_plugins/fx_plugin_bundle.dart';
import 'package:archive/archive.dart';

/// A plugin's WGSL the engine's own tests open (the fx SDK's fixtures):
/// `endless`, `float` and the rest — read from the app's copy of the SDK.
String fxPluginFixture(String name) =>
    File('$fxSdkCopy/fixtures/$name.wgsl').readAsStringSync();

/// The WGSL of the SDK's example [name] — a folder of [fxPluginExamples],
/// `invert`, `blur` and the rest — which the engine's own tests open as
/// well (11-08 design ⑥: the fx tests open the examples as they are).
String fxPluginExample(String name) => File(
  '$fxPluginExamples/$name/plugin.wgsl',
).readAsStringSync();

/// The app's copy of the fx SDK's sources at the tag the engine takes —
/// Dart reads no crate. The engine's test holds it to the tag byte for byte
/// and writes it again when the tag moves
/// (packages/gpu_engine/rust/src/kernels/plugin/sdk_copy_tests.rs).
const fxSdkCopy = 'test/fixtures/fx/sdk';

/// Where the SDK's examples lie, each a plugin's folder.
const fxPluginExamples = '$fxSdkCopy/examples';

/// A plugin's file as fx spec 2 has it: [source] and [description]'s text —
/// or [said], where a test writes the text itself —, either left out where
/// told [withoutSource] or [withoutDescription].
Uint8List fxPluginFileOf(
  FxPluginDescription description, {
  String source = '',
  String? said,
  bool withoutSource = false,
  bool withoutDescription = false,
}) {
  final archive = Archive();
  if (!withoutSource) {
    archive.add(ArchiveFile.bytes(fxPluginSourceEntry, utf8.encode(source)));
  }
  if (!withoutDescription) {
    archive.add(
      ArchiveFile.bytes(
        fxPluginDescriptionEntry,
        utf8.encode(said ?? jsonEncode(description.toJson())),
      ),
    );
  }
  return ZipEncoder().encodeBytes(archive);
}

/// [description]'s text as `anicel-fx pack` writes it: the Anicel the
/// plugin needs, [version], said last in it.
String fxPluginSaidNeeding(FxPluginDescription description, String version) =>
    jsonEncode({...description.toJson(), 'anicel': version});

/// An Anicel no build is.
const laterAnicel = '4000000000.0.0';

/// A description of the spec this app speaks for [id] — named [name], or
/// its id, made by [vendor] — its [params] as the file says them.
FxPluginDescription fxPluginDescriptionOf(
  String id, {
  String? name,
  String vendor = 'Test',
  String version = '1',
  List<Object?> params = const [],
  List<Object?>? groups,
}) => FxPluginDescription.fromJson({
  'spec': FxPluginDescription.specVersion,
  'id': id,
  'name': name ?? id,
  'vendor': vendor,
  'version': version,
  'can': ['gpu'],
  'groups': ?groups,
  'params': params,
})!;
