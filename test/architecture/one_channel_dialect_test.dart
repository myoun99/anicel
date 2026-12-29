import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// THE CHANNEL HAS NO COMPILER, SO THIS IS ITS TYPE CHECK.
///
/// `FolderPicker.decodeChannelAnswer` accepts exactly one shape for a
/// success — `{status: granted, items: [{path, bookmark}]}` — and treats
/// anything else as UNAVAILABLE, deliberately: a native that grows a case
/// Dart has not learned yet should be loud rather than look like a user
/// who changed their mind.
///
/// 🚨That loudness has one blind spot, and it shipped: the two coordinated
/// file helpers on iOS and macOS answered `{status: granted, path: …}`,
/// the single-item dialect. Dart read every one of those as unavailable,
/// so `replaceFileCoordinated` and `readFileCoordinated` returned false no
/// matter what the platform actually did. The provider-refusal save wrote
/// its archive, handed it to NSFileCoordinator, watched the replace
/// SUCCEED, and then told the user 「the location refused both a direct
/// write and a coordinated replace」 (실기 08-27, iPhone). Nothing failed
/// except the sentence Dart and Swift use to agree.
///
/// So: every native payload that says `granted` must carry `items`.
///
/// 🚨And one more it cannot see: WHAT stands behind a key. The day the
/// floors went to iOS 17 and macOS 15 (2026-12-29), `"path": url.path`
/// changed its meaning with no line of it touched — from iOS 16 and macOS 13
/// on a URL has a `path(percentEncoded:)` too, and where the asker takes
/// `Any`, Swift hands over that function. It built with no word, and a file
/// picked on the Mac opened nothing. So a runner says a URL's part is a
/// String as it reads it, whoever it is for.
void main() {
  test('every native "granted" payload speaks the ITEMS dialect', () {
    final offenders = <String>[];
    for (final path in const [
      'ios/Runner/AppDelegate.swift',
      'macos/Runner/MainFlutterWindow.swift',
      'android/app/src/main/kotlin/com/myoun/anicel/MainActivity.kt',
    ]) {
      final file = File(path);
      if (!file.existsSync()) {
        fail('$path is missing — this test guards a channel it cannot find');
      }
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i += 1) {
        final line = lines[i];
        // Swift spells it `"status": "granted"`, Kotlin `"status" to
        // "granted"`; both put the pair on one line.
        if (!line.contains('"granted"')) {
          continue;
        }
        // Prose about the word is not a payload — and the runners
        // explain this vocabulary at length, on purpose.
        final code = line.trimLeft();
        if (code.startsWith('//') || code.startsWith('*')) {
          continue;
        }
        // The Kotlin builder spans lines, so the item key is allowed to
        // arrive on the NEXT one.
        final window = [
          line,
          if (i + 1 < lines.length) lines[i + 1],
        ].join('\n');
        if (!window.contains('items')) {
          offenders.add('$path:${i + 1}  ${line.trim()}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'A granted payload without `items` decodes as UNAVAILABLE in '
          'Dart, which reads as "the platform refused" for an operation '
          'that succeeded.\n${offenders.join('\n')}',
    );
  });

  test("a runner reads a URL's part as a String, by name", () {
    // Each of these is a function too from iOS 16 and macOS 13 on.
    final part = RegExp(r'\.(path|host|query|fragment|user|password)\b(?!\()');
    // Said to be a String where it is read, or handed to what takes no other.
    final said = RegExp(
      r'(let|var) \w+: String = [^,]*\.\w+$|[aA]tPath: [\w.]+\.path\)',
    );
    final offenders = <String>[];
    var read = 0;
    for (final folder in const ['ios/Runner', 'macos/Runner']) {
      for (final file in Directory(folder).listSync().whereType<File>()) {
        if (!file.path.endsWith('.swift')) continue;
        final lines = file.readAsLinesSync();
        for (final (i, line) in lines.indexed) {
          final code = line.trim();
          if (code.startsWith('//') || !part.hasMatch(code)) continue;
          read += 1;
          if (!said.hasMatch(code)) {
            offenders.add('${file.path}:${i + 1}  $code');
          }
        }
      }
    }
    expect(read, greaterThan(4), reason: 'the runners read none: look again');
    expect(
      offenders,
      isEmpty,
      reason:
          'Where Any is asked for, Swift reads these as functions, which no '
          'channel carries: write `let path: String = url.path` and hand '
          'over that.\n${offenders.join('\n')}',
    );
  });
}
