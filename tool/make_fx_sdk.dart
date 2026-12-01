// Packs the Anicel fx plugin SDK into the one zip the site offers
// (fx-plugin-sdk-publish: the site's developer page and an SDK zip, no link
// to this repository):
//
//   dart tool/make_fx_sdk.dart <folder>
//
// writes <folder>/anicel-fx-sdk-<spec>.zip — under one folder, the files
// git tracks, as this checkout holds them, of the SDK's README (sdk/fx) and
// of the two crates the SDK publishes whole (MIT, each in a LICENSE of its
// own): fx_wgsl, what the app reads a plugin with, and anicel_fx, the
// `anicel-fx` command and the examples. They lie side by side as they lie
// in the engine's workspace, so the command's path to fx_wgsl holds in the
// zip. The spec is the one every example says, which the app's own test
// holds to the spec it reads
// (an_sdk_example_opens_as_the_app_reads_it_test.dart).
//
// 🗣️유저 fx-plugin-sdk-publish-Q10 (2026-12-02, 「2번으로 가자」): the
// command is Rust the maker builds, on the source the app checks with.
// ⛔The crates stay in the workspace and are packed from there, not moved
// to sdk/: a path dependency outside the workspace's root names the engine
// anew in every checkout's build (tool/cargo_turn.sh).
// ↩️Till then the zip was sdk/fx whole — spec 1's crate and its example.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Where each part of the SDK lies in the repository, by its folder in the
/// zip — the README's folder at the zip's top.
const sdkParts = {
  '': 'sdk/fx',
  'fx_wgsl': 'packages/gpu_engine/rust/native/fx_wgsl',
  'anicel_fx': 'packages/gpu_engine/rust/native/anicel_fx',
};

/// Where the examples lie in the SDK, each a plugin's folder.
const sdkExamples = 'anicel_fx/examples';

/// The spec every example in [files] says in its plugin.json.
int specOf(Map<String, List<int>> files) {
  final said = {
    for (final MapEntry(key: path, value: bytes) in files.entries)
      if (path.startsWith('$sdkExamples/') && path.endsWith('/plugin.json'))
        (jsonDecode(utf8.decode(bytes)) as Map<String, Object?>)['spec'],
  };
  if (said.length != 1 || said.single is! int) {
    throw StateError('the examples say no one spec: $said');
  }
  return said.single! as int;
}

/// The zip's folder, and the file's name without `.zip`.
String sdkName(int spec) => 'anicel-fx-sdk-$spec';

/// The SDK zip of [files] — each one's path in the SDK and its bytes —
/// under one folder named for the spec its examples say.
({String name, Uint8List bytes}) sdkZip(Map<String, List<int>> files) {
  final name = sdkName(specOf(files));
  final archive = Archive();
  for (final MapEntry(key: path, value: bytes) in files.entries) {
    archive.addFile(ArchiveFile.bytes('$name/$path', bytes));
  }
  return (name: '$name.zip', bytes: ZipEncoder().encodeBytes(archive));
}

/// The SDK's files as this checkout holds them, by their paths in the SDK
/// — those git tracks under [sdkParts], each listed by [listed].
Map<String, List<int>> sdkFiles(
  List<String> Function(String folder) listed,
) => {
  for (final MapEntry(key: part, value: folder) in sdkParts.entries)
    for (final path in listed(folder))
      [if (part.isNotEmpty) part, path.substring(folder.length + 1)].join('/'):
          File(path).readAsBytesSync(),
};

/// The files git tracks under [folder], by their paths from the checkout.
List<String> tracked(String folder) {
  final listed = Process.runSync('git', ['ls-files', '-z', '--', folder]);
  if (listed.exitCode != 0) throw StateError('git ls-files: ${listed.stderr}');
  return [
    for (final path in '${listed.stdout}'.split('\x00'))
      if (path.isNotEmpty) path,
  ];
}

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dart tool/make_fx_sdk.dart <folder>');
    exit(64);
  }
  final zip = sdkZip(sdkFiles(tracked));
  final out = File('${args.single}/${zip.name}');
  out.parent.createSync(recursive: true);
  out.writeAsBytesSync(zip.bytes);
  stdout.writeln(out.path);
}
