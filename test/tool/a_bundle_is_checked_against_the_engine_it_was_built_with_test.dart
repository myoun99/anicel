import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/bash_executable.dart';

/// 🗣️유저 12-02 (builds-go-out-from-a-head-every-platform-has-checked-Q6
/// 「순정으로 굽는다」): the release round lends the SDK the stock engine for
/// its Windows build and puts the patched one back right after, so the
/// bundle check that runs later is told which engine the bundle was built
/// with. Round 1106 stood without it (12-03 08:21): a bundle byte for byte
/// the stock DLL, refused against the patched one the SDK held again.
void main() {
  late Directory scratch;
  late String bundle;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('bundle_check');
    final root = scratch.path.replaceAll(r'\', '/');
    bundle = '$root/x64/runner/Release';
    Directory('$bundle/data/flutter_assets').createSync(recursive: true);
    File('$bundle/flutter_windows.dll').writeAsBytesSync(List.filled(1000, 1));
    File('$bundle/Anicel.exe').writeAsStringSync('');
    File('$bundle/data/app.so').writeAsStringSync('');
    File('$bundle/data/icudtl.dat').writeAsStringSync('');
  });
  tearDown(() => scratch.deleteSync(recursive: true));

  String engineOf(int bytes) {
    final path = '${scratch.path.replaceAll(r'\', '/')}/engine.dll.stock';
    File(path).writeAsBytesSync(List.filled(bytes, 2));
    return path;
  }

  Future<ProcessResult> check(String engine) => Process.run(
    bashExecutable,
    ['tool/windows_bundle_check.sh', bundle],
    environment: {'WINDOWS_BUNDLE_ENGINE': engine},
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );

  test('a bundle the size of the engine it was built with is consistent — '
      'whatever the SDK holds now', () async {
    final run = await check(engineOf(1000));
    expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
  });

  test('a bundle of another size is refused, and the refusal names the '
      'engine it was held against', () async {
    final engine = engineOf(999);
    final run = await check(engine);
    expect(run.exitCode, 1, reason: '${run.stdout}${run.stderr}');
    expect(run.stdout, contains(engine));
  });

  test('an engine named that is not there: could not tell', () async {
    final run = await check('${scratch.path.replaceAll(r'\', '/')}/none.dll');
    expect(run.exitCode, 2, reason: '${run.stdout}${run.stderr}');
  });
}
