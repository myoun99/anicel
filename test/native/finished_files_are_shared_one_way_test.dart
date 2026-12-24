import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/share_sheet.dart';

import '../helpers/source_body.dart';
import '../helpers/temp_dir.dart';

/// 🗣️a-finished-film-is-handed-to-another-app-Q1 (유저 2026-12-24: 「폰과
/// 태블릿에만 둔다」): the device's share window, [ShareSheet]'s call and the
/// two runners' answer to it.
///
/// ⚠️The runners' half is a SOURCE PIN: a channel has no compiler, and no
/// machine this suite runs on is a tablet. What the window shows, and what
/// the app picked there receives, is the device's to show.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory temp;
  late String film;
  late List<MethodCall> asked;

  /// What the runner answers, or how it fails.
  late Future<Object?> Function() answer;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('qa-share');
    film = (File('${temp.path}/Cut.mp4')..writeAsStringSync('film')).path;
    asked = [];
    answer = () async => 'opened';
    messenger.setMockMethodCallHandler(ShareSheet.channel, (call) {
      asked.add(call);
      return answer();
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(ShareSheet.channel, null);
    deleteTempQuietly(temp);
  });

  const from = Rect.fromLTWH(1, 2, 30, 40);
  const document = 'content://drive/document/7';

  test('the runner is handed the files as they are said, and the button the '
      'window hangs on', () async {
    expect(
      await ShareSheet.open([film, document], from: from),
      ShareAnswer.opened,
    );

    expect(asked.single.method, ShareSheet.openMethod);
    expect(asked.single.arguments, {
      'files': [film, document],
      'from': [1.0, 2.0, 30.0, 40.0],
    });
  });

  test('a file that is gone opens no window', () async {
    File(film).deleteSync();
    expect(
      await ShareSheet.open([film, document], from: from),
      ShareAnswer.refused,
    );
    expect(asked, isEmpty);
  });

  test('what the runner answers is what came of it — one that failed, or is '
      'none, did not open it', () async {
    for (final said in ShareAnswer.values) {
      answer = () async => said.name;
      expect(await ShareSheet.open([film], from: from), said);
    }
    answer = () => throw PlatformException(code: 'share');
    expect(await ShareSheet.open([film], from: from), ShareAnswer.refused);
    messenger.setMockMethodCallHandler(ShareSheet.channel, null);
    expect(await ShareSheet.open([film], from: from), ShareAnswer.refused);
  });

  test('the two mobiles have the window, and no computer', () {
    expect(
      [
        for (final os in ['android', 'ios', 'windows', 'macos', 'linux'])
          if (ShareSheet.opensOn(os)) os,
      ],
      ['android', 'ios'],
    );
  });

  const kotlin = 'android/app/src/main/kotlin/com/myoun/anicel';

  test('both runners answer the one call by its names', () {
    for (final (path, method, argument) in [
      ('$kotlin/ShareSheetWire.kt', '"%" ->', '>>("%")'),
      ('ios/Runner/AppDelegate.swift', 'case "%":', 'said?["%"]'),
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, contains('"${ShareSheet.channel.name}"'), reason: path);
      expect(
        source,
        contains(method.replaceAll('%', ShareSheet.openMethod)),
        reason: path,
      );
      expect(source, contains(argument.replaceAll('%', 'files')), reason: path);
      for (final said in [ShareAnswer.opened, ShareAnswer.refused]) {
        expect(source, contains('"${said.name}"'), reason: path);
      }
    }
  });

  test('🚨Android is asked for no window its message cannot hold: past half '
      'its buffer it sends none and says nothing (2026-12-24, 1000 pictures '
      'on the emulator)', () {
    final wire = File('$kotlin/ShareSheetWire.kt').readAsStringSync();
    final show = sourceBodyOf(wire, 'private fun show(');
    expect(
      show.indexOf('sizeOf(window) > MOST_SAID'),
      allOf(isNonNegative, lessThan(show.indexOf('startActivity(window)'))),
    );
    expect(show, contains('"${ShareAnswer.tooMany.name}"'));
    expect(wire, contains('const val MOST_SAID = 400 * 1024'));
  });

  test('🚨Android lets the app picked read what it was handed and nothing '
      'else: the provider is closed to every other, and hands on no more '
      'than a read', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final provider = manifest.substring(
      manifest.indexOf('android:name=".HandedFile"'),
    );
    final said = provider.substring(0, provider.indexOf('/>'));
    expect(said, contains(r'android:authorities="${applicationId}.handed_file"'));
    expect(said, contains('android:exported="false"'));
    expect(said, contains('android:grantUriPermissions="true"'));

    final file = File('$kotlin/HandedFile.kt').readAsStringSync();
    expect(file, contains(r'.authority("${context.packageName}.handed_file")'));
    expect(file, contains('ParcelFileDescriptor.MODE_READ_ONLY'));

    final share = sourceBodyOf(
      File('$kotlin/ShareSheetWire.kt').readAsStringSync(),
      'private fun show(',
    );
    expect(share, contains('Intent.FLAG_GRANT_READ_URI_PERMISSION'));
    expect(share, isNot(contains('WRITE')));
    expect(share, contains('Intent.ACTION_SEND_MULTIPLE'));
  });

  test('🚨the iPad\'s window is hung on the button — one hung on nothing '
      'ends the app — and its files are the app\'s own to read: the export '
      'picker takes a copy of what is handed over', () {
    final runner = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    final open = sourceBodyOf(runner, 'private func open(files:');
    expect(open, contains('popoverPresentationController?.sourceView'));
    expect(open, contains('popoverPresentationController?.sourceRect'));
    expect(runner, contains('asCopy: !grants)'));
  });
}
