import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🗣️store-distribution-plan-Q2 (유저 2026-10-30 「MS 스토어도 지금 시작」):
/// the Microsoft Store package is the Windows release build, packed by
/// `tool/msix_pack.sh` with `windows/msix/AppxManifest.xml`. Only the
/// control tower's round runs that script, so what would fail first at
/// Partner Center is read here — and what it packs is read back out of the
/// package by `tool/msix_pack_test.sh`, by hand (the suite starts no
/// process).
void main() {
  final manifest = File('windows/msix/AppxManifest.xml').readAsStringSync();
  final script = File('tool/msix_pack.sh').readAsStringSync();

  test('the manifest starts the executable the Windows build makes', () {
    final binary = RegExp(r'set\(BINARY_NAME "([^"]+)"\)')
        .firstMatch(File('windows/CMakeLists.txt').readAsStringSync())
        ?.group(1);
    expect(binary, isNotNull);
    expect(manifest, contains('Executable="$binary.exe"'));
  });

  test('every logo the manifest names is drawn at a scale the index picks',
      () {
    final names = RegExp(r'(?:Logo>|Logo=")Assets\\([A-Za-z0-9]+)\.png')
        .allMatches(manifest)
        .map((m) => m[1]!)
        .toSet();
    expect(names, {'StoreLogo', 'Square150x150Logo', 'Square44x44Logo'});
    final drawn = Directory('windows/msix/Assets')
        .listSync()
        .map((f) => f.uri.pathSegments.last)
        .toList();
    for (final name in names) {
      expect(
        drawn.where((f) => f.startsWith('$name.scale-')),
        isNotEmpty,
        reason: name,
      );
    }
  });

  test('the script fills every value the manifest leaves open', () {
    final open = RegExp('@([A-Z_]+)@')
        .allMatches(manifest)
        .map((m) => m[1]!)
        .toSet();
    expect(open, {
      'NAME',
      'PUBLISHER',
      'PUBLISHER_DISPLAY_NAME',
      'VERSION',
      'ARCH',
    });
    for (final value in open) {
      expect(script, contains('s|@$value@|'), reason: value);
    }
  });

  test('the ARM build is packed by the same script and manifest, from its '
      'own build, beside the x64 package — and its build uploads it', () {
    // 관제 12-14 (the-windows-arm64-build-ships-an-msix-for-the-store):
    // one identity, version and set of capabilities, so one submission
    // takes both with no new review of what the app may do.
    expect(manifest, contains('ProcessorArchitecture="@ARCH@"'));
    expect(script, contains('  x64|arm64) ;;'));
    expect(script, contains(r'build=build/windows/$arch/runner/Release'));
    expect(script, contains('out=build/windows/msix\n'));
    expect(
      script,
      contains(r'[ "$arch" = x64 ] || out=build/windows/msix-$arch'),
    );
    final arm = File('.github/workflows/windows-arm64-release.yml')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    expect(arm, contains(r'bash tool/msix_pack.sh "$BUILD_NUMBER" arm64'));
    expect(arm, contains('ProcessorArchitecture="arm64"'));
    expect(arm, contains(r'${{ runner.temp }}/Anicel-windows-arm64.msix'));
  });

  // 🗣️open-door-windows-open-with-Q3 (유저 2026-12-16 「.anicel 만 연결 —
  // 1.0.1 부터」): Explorer opens a project in Anicel; what Anicel only
  // imports keeps whatever opens it now.
  test('the package opens .anicel in the app, and no other type', () {
    final types = RegExp('<uap:FileType>([^<]*)</uap:FileType>')
        .allMatches(manifest)
        .map((m) => m[1])
        .toList();
    expect(types, ['.anicel']);
    expect(
      manifest,
      contains('<uap:Extension Category="windows.fileTypeAssociation">'),
    );
  });

  test('the version is one the Store takes: four parts, the first not 0, '
      'the fourth 0', () {
    final version = RegExp('^version="([^"]+)"', multiLine: true)
        .firstMatch(script)
        ?.group(1);
    expect(version, isNotNull, reason: 'the script names it on one line');
    final parts = version!.split('.');
    expect(parts, hasLength(4));
    expect(parts.first, isNot('0'));
    expect(parts.last, '0');
  });
}
