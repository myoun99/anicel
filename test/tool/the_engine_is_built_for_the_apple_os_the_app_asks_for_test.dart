import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../packages/gpu_engine/hook/apple_deployment_target.dart';

/// THE ENGINE'S C AND ITS RUST ARE BUILT FOR ONE LOWEST APPLE OS — the one
/// the build asks for (card release-2026-12-12, 관제 12-12: 1109's
/// TestFlight stood at the engine's link, libwebp compiled for iOS 26.5
/// and linked for 10.0, 「Undefined symbols … ___chkstk_darwin」).
///
/// cargo is a process no test here starts, and no Apple build runs on
/// this machine: what is asked is the variable and its value, and that the
/// hook hands them to cargo for both Apple OSes.
void main() {
  String said(MapEntry<String, String> entry) => '${entry.key}=${entry.value}';

  test('iOS and macOS each by the variable cc and rustc both read', () {
    expect(
      said(appleDeploymentTarget(iOS: true, major: 15, minor: 0, patch: 0)),
      'IPHONEOS_DEPLOYMENT_TARGET=15.0',
    );
    expect(
      said(appleDeploymentTarget(iOS: false, major: 12, minor: 0, patch: 0)),
      'MACOSX_DEPLOYMENT_TARGET=12.0',
    );
    expect(
      said(appleDeploymentTarget(iOS: true, major: 17, minor: 2, patch: 1)),
      'IPHONEOS_DEPLOYMENT_TARGET=17.2.1',
    );
  });

  test('the hook hands cargo the version the build asks for, on iOS and on '
      'macOS', () {
    final hook = File(
      'packages/gpu_engine/hook/build.dart',
    ).readAsStringSync();
    expect(hook, contains('...?_lowestAppleOs(input.config.code),'));
    expect(hook, contains('OS.iOS => (true, code.iOS.deploymentVersion),'));
    expect(
      hook,
      contains('OS.macOS => (false, code.macOS.deploymentVersion),'),
    );
  });
}
