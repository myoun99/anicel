import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../packages/gpu_engine/hook/apple_deployment_target.dart';

/// THE ENGINE'S C AND ITS RUST ARE BUILT FOR ONE LOWEST APPLE OS — the one
/// the build asks for (card release-2026-12-12, 관제 12-12: 1109's
/// TestFlight stood at the engine's link, libwebp compiled for iOS 26.5
/// and linked for 10.0, 「Undefined symbols … ___chkstk_darwin」).
///
/// And no later than the app itself says (card the-mac-app-says-macos-12-and-
/// three-of-its-libraries-say-13, 2026-12-29: Flutter asks every hook for
/// macOS 13, and the engine it made opened on no macOS 12).
///
/// cargo is a process no test here starts, and no Apple build runs on
/// this machine: what is asked is the variable and its value, and that the
/// hook hands them to cargo for both Apple OSes. Of the app as it is built,
/// tool/apple_opens_on_its_oldest.sh asks on a Mac.
void main() {
  String said({required bool iOS, required String asked, String? project}) {
    final MapEntry(:key, :value) = appleDeploymentTarget(
      iOS: iOS,
      asked: asked,
      project: project ?? File(appleProject(iOS: iOS)).readAsStringSync(),
    );
    return '$key=$value';
  }

  test('iOS and macOS each by the variable cc and rustc both read, as the '
      'app says it and not as Flutter does', () {
    expect(said(iOS: false, asked: '13.0.0'), 'MACOSX_DEPLOYMENT_TARGET=12.0');
    expect(said(iOS: true, asked: '26.0.0'), 'IPHONEOS_DEPLOYMENT_TARGET=15.0');
  });

  test('the build that asks for an older one is given that', () {
    expect(said(iOS: false, asked: '11.5.0'), 'MACOSX_DEPLOYMENT_TARGET=11.5.0');
  });

  test('of versions the lower by its numbers, not its letters', () {
    const project = '''
				MACOSX_DEPLOYMENT_TARGET = 14.10;
				MACOSX_DEPLOYMENT_TARGET = 14.9.1;
				IPHONEOS_DEPLOYMENT_TARGET = 9.0;
''';
    expect(
      said(iOS: false, asked: '15.0.0', project: project),
      'MACOSX_DEPLOYMENT_TARGET=14.9.1',
    );
  });

  test('a project that says none is an error, never what Flutter hands', () {
    expect(
      () => said(iOS: false, asked: '13.0.0', project: ''),
      throwsStateError,
    );
  });

  test('the hook hands cargo that version, on iOS and on macOS, and says it '
      'read where the app says it', () {
    final hook = File(
      'packages/gpu_engine/hook/build.dart',
    ).readAsStringSync();
    expect(hook, contains('...?_lowestAppleOs(input),'));
    expect(
      hook,
      contains(
        'iOS ? code.iOS.deploymentVersion : code.macOS.deploymentVersion;',
      ),
    );
    // Else a build after the app's own version changed ships the old engine,
    // and a kept copy (shared_copies.dart) is taken for it.
    expect(hook, contains('    ?_appleProject(input),\n  ];'));
  });
}
