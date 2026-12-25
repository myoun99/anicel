import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Card the-arm64-launch-check-is-content-with-the-splash (보드/인프라
/// 2026-12-22): nobody here owns an ARM PC, so the launch on GitHub's runner
/// is all that says the build opens — and it looked for a window titled
/// Anicel, which the launch's picture is before the engine draws anything.
/// tool/windows_first_frame.ps1 waits for the app's own first frame; what the
/// workflow makes of its answer is pinned here.
void main() {
  final workflow = File(
    '.github/workflows/windows-arm64-release.yml',
  ).readAsStringSync().replaceAll('\r\n', '\n');
  String step(String name, String next) => workflow.substring(
    workflow.indexOf('      - name: $name\n'),
    workflow.indexOf('      - name: $next\n'),
  );

  test('a build that draws no first frame is red, once its picture is taken',
      () {
    final launch = step('Launch', "Upload the launch's picture");
    final order = [
      r'& .\tool\windows_first_frame.ps1 -Id $app.Id',
      r'$drawn = $LASTEXITCODE',
      r'$picture.Save(',
      r'if ($drawn -ne 0) {'
          '\n            Write-Output "::error::launch: \$said"'
          '\n            exit 1\n',
      '\n          exit 0\n',
    ].map(launch.indexOf).toList();
    expect(order, everyElement(isNonNegative));
    expect(order, orderedEquals(order.toList()..sort()));
    expect(launch, isNot(contains('::warning::')));
  });

  test('the picture of the launch goes up whatever the launch said', () {
    final upload = step("Upload the launch's picture", 'Package');
    expect(upload, contains('        if: success() || failure()\n'));
  });
}
