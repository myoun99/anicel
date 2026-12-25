import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/store_notes.dart' show kNoneChosen;

/// 🗣️play-auto-upload (유저 2026-10-31 「지금 빌드시 자동으로 올리는것도
/// 할수있나? 플레이스토어쪽?」): `tool/play_upload.sh` publishes a bundle on
/// the closed test. Only the control tower's round runs it and a wrong step
/// reaches testers, so what it must not get wrong is read here. No test may
/// start it (`tests_do_not_race_the_code_test`): 📏it ran against a stand-in
/// for Google when written, every step in this order and each refusal
/// stopping there — and again on 2026-12-25 with what is new in the bundle:
/// told, none chosen yet, and one refused before Play was asked anything.
///
/// `tool/play_universal_apk.sh` (store-distribution-plan-Q8 · 유저
/// 2026-12-11 「사이트에 apk랑 플레이스토어 테스터등록 이렇게 두개」) fetches
/// the APK Play signed for the site, through the same token and call
/// (`tool/play_api.sh`). 📏It ran against a stand-in for Google when written,
/// and its listing call against Play itself (build 1108).
void main() {
  final script = File('tool/play_upload.sh').readAsStringSync();
  final api = File('tool/play_api.sh').readAsStringSync();
  final apk = File('tool/play_universal_apk.sh').readAsStringSync();

  int at(String step) {
    final found = script.indexOf(step);
    expect(found, isNonNegative, reason: step);
    return found;
  }

  const checkBranch = r'if [ "$mode" = --check ]';

  test('it makes the notes before Play is asked anything, then uploads, names '
      'the release and validates before it publishes', () {
    final steps = [
      'dart tool/store_notes.dart',
      "'opening an edit'",
      "'uploading the bundle'",
      "'reading the listing'",
      r'dart "$tree/tool/play_release.dart"',
      "'naming the release'",
      "'validating the edit'",
      checkBranch,
      "'publishing'",
    ].map(at).toList();
    expect(steps, orderedEquals(steps.toList()..sort()));
  });

  test('--check throws the edit away and leaves before publishing', () {
    final branch = script.substring(at(checkBranch), at("'publishing'"));
    expect(branch, contains("'throwing the edit away'"));
    expect(branch, contains('exit 0'));
  });

  test('the release goes to every tester of the closed test, and no further',
      () {
    expect(script, contains(RegExp(r'^track=alpha\s*$', multiLine: true)));
    // What it says of the release is tool/play_release.dart's, held by its
    // own test (a_play_release_tells_what_is_new_in_the_listing_s_languages).
    expect(script, contains(r'"$track" "$number" "$version"'));
    expect(script, contains(r'--data-binary "@$work/release.json"'));
  });

  // 🗣️유저 2026-12-25, card play-shows-no-whats-new.
  test("what's new goes with it — without where none is chosen yet, and not "
      'at all where what is chosen does not hold', () {
    expect(script, contains(r'0) notes=("$work/notes/google-play") ;;'));
    expect(script, contains('\n  $kNoneChosen) echo '));
    expect(script, contains(r'*) die "the notes of $version were not made" ;;'));
  });

  test('both scripts sign with the one token, and keep no copy of it', () {
    for (final s in [script, apk]) {
      expect(s, contains(r'. "$(dirname "$0")/play_api.sh"'));
      expect(s, contains(r'token=$(play_token "$key") || exit 1'));
      expect(s, isNot(contains('openssl')));
    }
  });

  test('the key it writes out to sign with goes when the script does', () {
    expect(api, contains(r'''trap 'rm -rf "$work"' EXIT'''));
    expect(api, contains(r'rm -f "$work/key.pem"'));
  });

  test("a refused step stops the script, in Play's own words", () {
    expect(api, contains('--fail-with-body'));
    expect(api, contains(r'|| die "$what: $body"'));
  });

  test('the APK only reads: it opens no edit and sends nothing', () {
    expect(apk, isNot(contains('/edits')));
    expect(apk, isNot(contains('-X ')));
    expect(apk, contains(r'"$app/generatedApks/$number"'));
  });

  test('the APK is the one universal APK, and names who signed it', () {
    expect(apk, contains(r'[ "$universal" = 1 ]'));
    expect(apk, contains(r'echo "certificate=$certificate"'));
  });

  test('a cut-off download leaves no APK behind under its name', () {
    expect(apk, contains(r'-o "$out.part"'));
    final download = apk.indexOf(r'-o "$out.part"');
    final move = apk.indexOf(r'mv -f "$out.part" "$out"');
    expect(move, greaterThan(download));
  });
}
