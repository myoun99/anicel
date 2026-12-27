import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 관제 2026-12-27 (card the-two-app-store-uploads-wait-for-both-builds) ·
/// 유저 2026-11-30: a round goes out when every platform can. TestFlight's
/// build and the Mac App Store's are cut on one Mac and sent only when both
/// stand. What App Store Connect does with them is seen on a round; the
/// order that keeps one from going alone is pinned here.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  final shared = read('.github/workflows/app-stores.yml');
  final fastfile = read('ios/fastlane/Fastfile');

  /// Each step of the job, by its name.
  final steps = <String, String>{
    for (final step in shared.split(RegExp(r'\n(?=      - )')))
      if (RegExp(r'^      - name: (.*)$', multiLine: true).firstMatch(step)
          case final name?)
        name.group(1)!: step,
  };

  /// The lane [name] of [platform], from its line to the `end` it closes at.
  String lane(String platform, String name) {
    final block = RegExp(
      '^platform :$platform do\n(.*?)^end\$',
      multiLine: true,
      dotAll: true,
    ).firstMatch(fastfile)!.group(1)!;
    return RegExp(
      '^  lane :$name do\n(.*?)^  end\$',
      multiLine: true,
      dotAll: true,
    ).firstMatch(block)!.group(1)!;
  }

  test('one step sends, it is the last that can fail, and no step is let '
      'past a failure but the logs', () {
    final names = steps.keys.toList();
    expect(names.sublist(names.length - 6), [
      "iOS - Flutter's build",
      'iOS - archive and sign',
      "Mac - Flutter's build",
      'Mac - archive, sign, package',
      'Send',
      'Upload build logs',
    ]);
    expect(
      [
        for (final MapEntry(:key, :value) in steps.entries)
          if (value.contains('app_store_send')) key,
      ],
      ['Send'],
    );
    expect(shared, isNot(contains('continue-on-error')));
    expect(steps['Send'], isNot(contains('        if:')));
    expect('always()'.allMatches(shared), hasLength(1));
    expect(steps['Upload build logs'], contains('        if: always()\n'));
  });

  test('both are built and sent unless one is named', () {
    for (final (name, other) in [
      ("iOS - Flutter's build", 'mac'),
      ('iOS - archive and sign', 'mac'),
      ("Mac - Flutter's build", 'ios'),
      ('Mac - archive, sign, package', 'ios'),
    ]) {
      expect(
        steps[name],
        contains("        if: inputs.apps != '$other'\n"),
        reason: name,
      );
    }
    expect(
      steps['Send'],
      contains(
        '          [ "\$APPS" = mac ] || '
        'bundle exec fastlane ios app_store_send\n'
        '          [ "\$APPS" = ios ] || '
        'bundle exec fastlane mac app_store_send\n',
      ),
    );
    // A misspelt app would build nothing or everything.
    expect(
      steps['Which apps'],
      matches(RegExp(r"''\|ios\|mac\) .* ;;\n +\*\) .*; exit 1 ;;\n")),
    );
  });

  test('the lane that builds sends nothing, and the lane that sends asks '
      'first whether App Store Connect holds the number', () {
    for (final (platform, held) in [('ios', 'IOS'), ('mac', 'MAC_OS')]) {
      final build = lane(platform, 'app_store_build');
      expect(build, isNot(contains('upload_to_testflight')), reason: platform);
      final send = lane(platform, 'app_store_send');
      final asks = send.indexOf('next if app_store_connect_holds?("$held")');
      expect(asks, isNonNegative, reason: platform);
      expect(
        send.indexOf('upload_to_testflight('),
        greaterThan(asks),
        reason: platform,
      );
      expect(
        send,
        isNot(matches(RegExp(r'build_(mac_)?app\('))),
        reason: platform,
      );
    }
    expect('upload_to_testflight('.allMatches(fastfile), hasLength(2));
    // A package that did not come out is found before the other app goes.
    expect(
      lane('mac', 'app_store_build').trimRight(),
      endsWith('    mac_store_package'),
    );
  });

  test("the Fastfile's grammar is read on Linux, before a Mac is asked "
      'for', () {
    final ci = read('.github/workflows/ci.yml');
    final job = ci.substring(
      ci.indexOf('\n  analyze-and-test:'),
      ci.indexOf('\n  engine-target:'),
    );
    expect(
      job,
      contains(
        '      - if: matrix.shard == 0\n'
        '        run: ruby -c ios/fastlane/Fastfile\n',
      ),
    );
  });

  test('one app alone goes by the same steps, with the scope and the secrets '
      'they need', () {
    for (final (path, app) in [
      ('.github/workflows/testflight.yml', 'ios'),
      ('.github/workflows/mac-app-store.yml', 'mac'),
    ]) {
      expect(
        read(path),
        endsWith(
          '    permissions:\n'
          '      contents: read\n'
          '      actions: read\n'
          '    uses: ./.github/workflows/app-stores.yml\n'
          '    with:\n'
          '      build_number: \${{ inputs.build_number }}\n'
          '      apps: $app\n'
          '    secrets: inherit\n',
        ),
        reason: path,
      );
    }
  });

  test('the round names the number: none of the three makes one up', () {
    for (final name in ['app-stores', 'testflight', 'mac-app-store']) {
      final text = read('.github/workflows/$name.yml');
      expect(text, contains('        required: true\n'), reason: name);
      expect(text, isNot(contains('github.run_number')), reason: name);
      expect(text, isNot(contains('schedule:')), reason: name);
      expect(text, isNot(contains('  push:')), reason: name);
    }
  });
}
