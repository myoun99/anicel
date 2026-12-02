import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 12-02 (builds-go-out-from-a-head-every-platform-has-checked-Q6
/// 「순정으로 굽는다」): the release round lends the SDK the stock engine for
/// its Windows build and puts the patched one back right after, so the
/// bundle check that runs later is told which engine the bundle was built
/// with. Round 1106 stood without it (12-03 08:21): a bundle byte for byte
/// the stock DLL, refused against the patched one the SDK held again.
///
/// 🧪What the check does was run by hand on that round's bundle (12-03
/// 08:2x): with `WINDOWS_BUNDLE_ENGINE` naming the stock DLL it says the
/// bundle is consistent (exit 0); with nothing named, or an empty name, it
/// still holds the bundle against the SDK's engine and refuses it (exit 1).
/// The script itself is read here: a test starts no process.
void main() {
  final script = [
    for (final line in File('tool/windows_bundle_check.sh').readAsLinesSync())
      line.trim(),
  ];

  test('the engine held against is the one the round names — else the '
      "SDK's release engine, as a plain build used", () {
    expect(
      script,
      contains(
        r'ENGINE="${WINDOWS_BUNDLE_ENGINE:-$FLUTTER_ROOT/bin/cache/artifacts/'
        r'engine/windows-$ARCH-release/flutter_windows.dll}"',
      ),
    );
    expect(
      script.where((line) => line.startsWith('ENGINE=')),
      hasLength(1),
      reason: 'nothing after it puts another engine in its place',
    );
    expect(
      script,
      contains(r"""engine_size=$(wc -c < "$ENGINE" | tr -d ' ')"""),
    );
  });

  test('a refusal names the engine it held the bundle against', () {
    expect(
      script,
      contains(r'echo "    engine: $engine_size bytes  ($ENGINE)"'),
    );
  });
}
