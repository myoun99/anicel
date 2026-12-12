import '../../helpers/screens_left_of_the_engine.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/media/media_pool_picks.dart';

import '../../helpers/rail_group_button.dart';

/// 🗣️F-702-Q2 (유저 2026-12-12): 「파일 항목이 아닌 곳 어디든 — 풀의 빈 곳 ·
/// 다른 패널 · 캔버스」, the pool's own buttons on its sill keeping what it
/// picked (the answer's 「풀 안의 버튼(문턱의 보기 · 설정 · 위치 줄)은
/// 풀지 않는다」).
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  const pooled = 'C:/art/bg.png';

  testWidgets('a press on the pool\'s sill keeps what it picked; one on '
      'another panel lets it go', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          initialProject: createDefaultProject().copyWith(
            mediaAssets: [
              MediaAsset(path: pooled, name: 'bg', kind: MediaAssetKind.image),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    // The pool ships closed, one rail button away.
    await tester.tap(
      railGroupButton(EditorWorkspace.railGroupId(right: true, slot: 3)),
    );
    await tester.pumpAndSettle();

    Future<void> click(Finder at) async {
      await tester.tapAt(tester.getCenter(at), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
    }

    final picked = session.mediaPoolPicks.items;
    await click(find.byKey(const ValueKey<String>('media-asset-row-$pooled')));
    expect(picked.value, [const MediaPoolFileItem(pooled)]);

    await click(find.byKey(const ValueKey<String>('media-settings')));
    expect(picked.value, [const MediaPoolFileItem(pooled)], reason: 'its ⋮');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(picked.value, [const MediaPoolFileItem(pooled)]);

    await click(
      find
          .byWidgetPredicate((widget) {
            final key = widget.key;
            return key is ValueKey<String> &&
                key.value.startsWith('panel-tab-') &&
                key.value != 'panel-tab-media';
          })
          .first,
    );
    expect(picked.value, isEmpty, reason: 'another panel');
  });
}
