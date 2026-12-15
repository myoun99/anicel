import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// EVERY PRESS MENU OPENS ON A HOLD BY ONE LAW: `PressMenuRegion`'s
/// (`lib/src/ui/widgets/press_menu_region.dart`) — a primary press held for
/// the long-press time on the button it came down on (🗣️I-188 「길게누르기로도
/// 통일작동하게」 · F-709 「버튼안의 제스처만 인식하도록」).
///
/// The law has its own pins (`a_press_menu_takes_the_press_it_opened_on`),
/// and a site that hands its menu to the region opens on the hold with no
/// pin of its own — UNLESS it turns the hold off. One may: the ruler, whose
/// menu opens on a double click on one cell instead (🗣️F-709 「룰러는 …
/// 길게누르기가 아니라 같은칸 더블클릭으로」). A second that turns it off, or
/// that opens on a press of its own, is a decision this ledger must name.
void main() {
  const ledger = {
    // 🗣️F-709 (유저 2026-12-15): the ruler's menu, by a double click.
    'lib/src/ui/timeline/ruler_marker_layer.dart',
  };
  final turnsTheHold = RegExp(r'\bopens(OnHold|OnPress):');

  test('only the ledger\'s sites turn a press menu\'s hold off or open it on '
      'a press — and every site it names still does', () {
    expectSetMatchesLedger(
      [
        for (final file in dartFilesUnder('lib'))
          if (libPath(file) != 'lib/src/ui/widgets/press_menu_region.dart' &&
              turnsTheHold.hasMatch(file.readAsStringSync()))
            libPath(file),
      ],
      ledger,
      unledgered:
          'a press menu opens on the hold (PressMenuRegion\'s one law) — '
          'turning it off is a decision, written in this test\'s ledger '
          'with who made it',
      paidOff: 'these no longer turn the hold off — drop them here',
    );
  });
}
