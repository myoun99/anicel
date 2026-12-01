import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/handed_files.dart';

import '../helpers/source_body.dart';

/// open-door-files-app (tapping-an-anicel-file-in-the-files-app-opens-an-
/// empty-project, 유저 2026-11-26: 「아이패드에서 애니셀파일을 ios 파일앱으로
/// 직접클릭하면 앱은 열리는데 해당파일 읽는게아니라 그냥 새 앱 기동되서 빈
/// 초기프로젝트야. 전플랫폼도 확인해서」): what the iPad's Files app and the
/// Mac's Finder open Anicel with goes through the one door a pick goes
/// through.
///
/// A CHANNEL HAS NO COMPILER (`one_channel_dialect_test`), so this is the
/// handover's type check: each Apple runner hears the files the OS says,
/// says each as its picker says one, on [HandedFiles.channel], from the
/// first frame on — the law `MainActivity.hand` keeps on Android.
///
/// ⚠️A SOURCE PIN, because this suite runs no Apple runner: it can say each
/// part is there; a tapped file reaching a tab is the TestFlight build's to
/// show (ios-distribution-setup: CI guards no iOS start).
void main() {
  final channel = '"${HandedFiles.channel.name}"';
  const open = '"${HandedFiles.openMethod}"';

  /// The door's own parts, read the same in both runners.
  void expectTheDoor(String door, {required String handing}) {
    expect(door, contains('private let handedFilesChannel = $channel'));
    expect(door, contains('private let openHanded = $open'));
    expect(door, contains('private var heldForTheFirstFrame'));
    final hand = sourceBodyOf(door, handing);
    for (final step in [
      'where url.isFileURL',
      'grant(url)["items"]',
      'heldForTheFirstFrame?.append(contentsOf: items)',
      'invokeMethod(openHanded, arguments: items)',
      'return true',
    ]) {
      expect(hand, contains(step));
    }
    final firstFrame = sourceBodyOf(door, 'func firstFrame()');
    expect(firstFrame, contains('heldForTheFirstFrame = nil'));
    expect(firstFrame, contains('invokeMethod(openHanded, arguments: held)'));
  }

  test('the iPad hears a file handed to a scene connecting and to one up, '
      'as a plugin hears them, and says it from the first frame on', () {
    final source = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    final door = sourceBodyOf(
      source,
      RegExp(r'final class HandedFilesDoor\b'),
    );
    expect(door, contains('@objc(scene:willConnectToSession:options:)'));
    expect(door, contains('hand(connectionOptions?.urlContexts ?? [])'));
    expect(door, contains('@objc(scene:openURLContexts:)'));
    expect(door, contains('return hand(URLContexts)'));
    expectTheDoor(door, handing: 'private func hand(');

    final engine = sourceBodyOf(
      source,
      'func didInitializeImplicitFlutterEngine(',
    );
    expect(engine, contains('handedFiles.stand(messenger:'));
    expect(
      engine,
      contains('addSceneDelegate(handedFiles)'),
      reason: 'the scene delegate the Info.plist names forwards to these',
    );
    expect(
      source,
      contains('self.grantPayload(for: url)'),
      reason: 'a handed file is said by the code a pick says its files with',
    );
    final loaded = sourceBodyOf(
      sourceBodyOf(source, RegExp(r'class AnicelViewController\b')),
      'override func viewDidLoad()',
    );
    expect(loaded, contains('setFlutterViewDidRenderCallback'));
    expect(loaded, contains('handedFiles.firstFrame()'));
  });

  test('the Mac hears what Finder opens it with, as the app delegate hands '
      'it on, and says it from the first frame Dart says on', () {
    final source = File(
      'macos/Runner/MainFlutterWindow.swift',
    ).readAsStringSync();
    final door = sourceBodyOf(
      source,
      RegExp(r'final class HandedFilesDoor\b'),
    );
    expect(door, contains('@objc(handleOpenURLs:)'));
    // Swift's name for that selector (the door's comment says why): round
    // 1105's Mac build stopped on 'func handleOpenURLs('. What compiles is
    // the Mac runner's to say (apple-engine-tests.yml).
    expect(door, isNot(contains('func handleOpenURLs(')));
    expectTheDoor(door, handing: 'func handleOpen(');

    final woken = sourceBodyOf(source, 'override func awakeFromNib()');
    expect(woken, contains('handler.grantPayload(for: url)'));
    expect(
      woken,
      contains('.addApplicationLifecycleDelegate(handedFilesDoor)'),
    );
    final drawn = woken.indexOf('case "firstFrame":');
    expect(drawn, greaterThanOrEqualTo(0), reason: 'premise: Dart says it');
    expect(
      woken.substring(drawn, woken.indexOf('default:', drawn)),
      contains('handedFilesDoor?.firstFrame()'),
    );
  });
}
