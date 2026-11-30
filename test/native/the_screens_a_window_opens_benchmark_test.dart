@Tags(['benchmark'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';
import 'package:anicel/src/ui/home_page.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/semantics_as_the_app_runs.dart';
import '../helpers/settle_async.dart';

/// What the app's screens hold at a window size, by the app's own count
/// ([ScreenTexture.liveBytes]) — card a-fast-vertical-timeline-scroll-
/// paints-row-pictures-a-notch-behind-their-labels, 유저 2026-11-30 (-Q4's
/// memo): 「지금도 버퍼3장이 메모리 든다면 그냥 없애도됨. 대가는 물론
/// 확인」.
///
/// A test opens each screen on ONE surface (test/flutter_test_config.dart,
/// `_screenOnASurface`); the app opens three (`_AlternatedTextures`). So
/// what is printed is one surface of every screen open, its sides as the
/// app rounds them (`_screenSideStep`), and the three and two times of it.
///
/// 🔬What it found (2026-11-30, the default layout — the canvas and the
/// timeline's grid): a surface of each is 17 MB at 1920×1080, 32 MB at
/// 2880×1920 ×2, 38 MB at 2880×1920 ×1 and 44 MB at 3840×2160 ×1.5 — three
/// 51 to 132 MB. The Surface's GPU counter took one set as 150–170 MB (its
/// five- and six-surface builds against three): three to four times this
/// count, for a reason not yet known. Two surfaces have a screen drawn at
/// every frame wait every other one (`ScreenTurns.framesTillSubmitted`).
///
/// Run it alone: `flutter test --run-skipped --tags benchmark` this file,
/// `--dart-define=WINDOWS=2880x1920@2,1920x1080@1` for other windows.
const String _windows = String.fromEnvironment(
  'WINDOWS',
  defaultValue: '1920x1080@1,2880x1920@2,2880x1920@1,3840x2160@1.5',
);

void main() {
  opensTheEnginesScreens();

  String mb(int bytes) => (bytes / (1 << 20)).toStringAsFixed(1);

  for (final window in _windows.split(',')) {
    testWidgets('the screens a window of $window opens', (tester) async {
      final [size, ratio] = window.split('@');
      final [width, height] = [
        for (final side in size.split('x')) int.parse(side),
      ];
      tester.view.physicalSize = Size(width.toDouble(), height.toDouble());
      tester.view.devicePixelRatio = double.parse(ratio);
      addTearDown(tester.view.reset);
      final opened = <String>[];
      final open = debugOpenEngineScreen;
      debugOpenEngineScreen = (engine, width, height) {
        opened.add('${width}x$height');
        return open(engine, width, height);
      };
      addTearDown(() => debugOpenEngineScreen = open);
      final before = ScreenTexture.liveBytes;
      await tester.pumpWidget(
        MaterialApp(home: HomePage(initialProject: createDefaultProject())),
      );
      await lendBothClocks(tester, rounds: 50);
      await tester.pumpAndSettle();
      final one = ScreenTexture.liveBytes - before;
      // ignore: avoid_print
      print(
        '$window: ${opened.length} screens opened (${opened.join(' · ')}) · '
        'open now ${mb(one)} MB a surface ⇒ three ${mb(one * 3)} MB · '
        'two ${mb(one * 2)} MB',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await lendBothClocks(tester, rounds: 10);
      await tester.pumpAndSettle();
    }, semanticsEnabled: semanticsAsTheAppRuns);
  }
}
