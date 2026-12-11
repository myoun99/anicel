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

/// A plugin's file as fx spec 2 has it: [source] and [description]'s text,
/// either left out where told [withoutSource] or [withoutDescription].
Uint8List fxPluginFileOf(
  FxPluginDescription description, {
  String source = '',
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
        utf8.encode(jsonEncode(description.toJson())),
      ),
    );
  }
  return ZipEncoder().encodeBytes(archive);
}

/// A description of the spec this app speaks for [id] — named [name], or
/// its id, made by [vendor] — its [params] as the file says them.
FxPluginDescription fxPluginDescriptionOf(
  String id, {
  String? name,
  String vendor = 'Test',
  String version = '1',
  List<Object?> params = const [],
}) => FxPluginDescription.fromJson({
  'spec': FxPluginDescription.specVersion,
  'id': id,
  'name': name ?? id,
  'vendor': vendor,
  'version': version,
  'can': ['gpu'],
  'params': params,
})!;
