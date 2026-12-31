import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 유저 2027-01-01 (card the-apple-release-builds-are-made-on-the-users-mac):
/// the two store apps are built on the user's Mac. What it builds is seen
/// there; what it must not do, and what it must ask first, is pinned here.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  /// The code of [source], without its comment lines.
  String codeOf(String source) => [
    for (final line in source.split('\n'))
      if (!line.trimLeft().startsWith('#')) line,
  ].join('\n');

  final script = codeOf(read('tool/apple_release.sh'));
  final check = codeOf(read('.github/workflows/app-store-check.yml'));
  final fastfile = read('ios/fastlane/Fastfile');

  test('⛔it signs nothing and sends nothing until the user has said so', () {
    expect(script, contains('CODE_SIGNING_ALLOWED=NO'));
    expect(script, isNot(contains('-allowProvisioningUpdates')));
    expect(script, isNot(contains('exportArchive')));
    expect(script, isNot(contains('fastlane')));
    expect(script, isNot(contains('altool')));
  });

  test('it builds what every release is built by, for both, and never a '
      'number of its own', () {
    expect(script, contains(r'release_build.sh ios "$number" --no-codesign'));
    expect(script, contains(r'release_build.sh macos "$number"'));
    expect(script, isNot(contains('flutter build')));
    expect(script, contains(r'local number=$1 '));
  });

  test('a checkout that is not fit is no answer: each thing is asked before '
      'the first build', () {
    final build = script.substring(script.indexOf('\nbuild() {'));
    final asked = build.indexOf(r'why="$(unfit "$commit" "$tree")"');
    expect(asked, isNonNegative);
    expect(build.indexOf(r'archive "$platform"'), greaterThan(asked));
    final unfit = script.substring(
      script.indexOf('\nunfit() {'),
      script.indexOf('\narchive() {'),
    );
    for (final question in [
      'uname',
      'git status --porcelain',
      "--list 'origin/*'",
      'FLUTTER_VERSION',
      r'refs/apple-tests/$tree',
    ]) {
      expect(unfit, contains(question));
    }
    // Where it reads the version, there is one to read.
    expect(
      read('.github/workflows/app-stores.yml'),
      matches(RegExp(r"^  FLUTTER_VERSION: '[0-9.]+'$", multiLine: true)),
    );
    expect(
      read('.github/workflows/app-stores.yml'),
      contains('answered-at: refs/apple-tests'),
      reason: 'the mark both ways read',
    );
  });

  test("App Store Connect is asked on Linux with the repository's key, by "
      'lanes that build and send nothing', () {
    expect(check, contains('    runs-on: ubuntu-latest\n'));
    expect(check, contains('        options: [ready, holds]\n'));
    expect(check, contains(r'bundle exec fastlane ios "store_$ASK"'));
    expect(check, isNot(contains('MATCH_')));
    for (final name in ['store_ready', 'store_holds']) {
      final lane = RegExp(
        '^  lane :$name do\n(.*?)^  end\$',
        multiLine: true,
        dotAll: true,
      ).firstMatch(fastfile)!.group(1)!;
      expect(lane, contains('    asc_key\n'), reason: name);
      expect(lane, isNot(contains('upload_to_testflight')), reason: name);
      expect(lane, isNot(matches(RegExp(r'build_(mac_)?app\('))), reason: name);
    }
    expect(fastfile, contains('missing = ["IOS", "MAC_OS"]\n'));
  });
}
