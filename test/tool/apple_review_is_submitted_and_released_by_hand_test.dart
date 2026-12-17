import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Card the-round-submits-to-the-stores-itself (🗣️유저 12-14 Q7 = submit —
/// the round submits, the user releases; Q2 = staged): the Fastfile's
/// `submit` lanes and the workflow that runs them. What App Store Connect
/// does with them is seen on the first promoted build.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  test('both platforms submit through one helper — released by hand, '
      'phased, with nothing uploaded and only the notes written', () {
    final fastfile = read('ios/fastlane/Fastfile');
    final helper = RegExp(
      r'^def submit_for_review\(platform:\)\n(.*?)^end$',
      multiLine: true,
      dotAll: true,
    ).firstMatch(fastfile)!.group(1)!;
    for (final word in [
      'submit_for_review: true,',
      'automatic_release: false,',
      'phased_release: true,',
      'skip_binary_upload: true,',
      'skip_screenshots: true,',
      'metadata_path: File.expand_path(ENV.fetch("STORE_NOTES")),',
    ]) {
      expect(helper, contains(word));
    }
    final keys = [
      for (final key in RegExp(r'^ +(\w+):', multiLine: true)
          .allMatches(helper))
        key.group(1),
    ];
    expect(
      keys.toSet(),
      hasLength(keys.length),
      reason: 'Ruby lets a key said twice take its last word — '
          '「automatic_release: true,」 under the false one released '
          '(검증/메인PC 12-16)',
    );
    expect(
      'automatic_release'.allMatches(fastfile),
      hasLength(1),
      reason: '⛔no lane here releases',
    );
    expect(fastfile, contains('submit_for_review(platform: "ios")'));
    expect(fastfile, contains('submit_for_review(platform: "osx")'));
    expect(
      RegExp('submit_for_review\\(platform:').allMatches(fastfile),
      hasLength(3),
      reason: 'the helper and its two callers',
    );
  });

  test('the workflow is asked for, runs on Linux, and hands its inputs '
      'through the environment', () {
    final workflow = read('.github/workflows/store-submit.yml');
    final on = RegExp(r'^on:\n(.*?)^\S', multiLine: true, dotAll: true)
        .firstMatch(workflow)!
        .group(1)!;
    expect(
      [
        for (final key in RegExp(r'^  (\S+):', multiLine: true).allMatches(on))
          key.group(1),
      ],
      ['workflow_dispatch'],
      reason: '⛔no schedule, push or pull request starts a submission — '
          'only the round asks (검증/메인PC 12-16: pull_request stayed green)',
    );
    expect(workflow, contains('    runs-on: ubuntu-latest\n'));
    expect(workflow, contains(r'BUILD_NUMBER: ${{ inputs.build_number }}'));
    expect(workflow, isNot(contains(r'run: ${{')));
    expect(
      RegExp(r'\$\{\{ inputs\.').allMatches(workflow),
      hasLength(2),
      reason: 'each input once, into env',
    );
    expect(workflow, contains('dart tool/store_notes.dart'));
    expect(workflow, contains(r'bundle exec fastlane "$platform" submit'));
  });
}
