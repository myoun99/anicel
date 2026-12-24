import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show addLayerKinds;
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show layerKindDisplayName, layerKindIcon;
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import '../helpers/app_icon_button_probe.dart';
import '../helpers/app_shortcuts.dart';
import '../helpers/dart_sources.dart';

/// ⑤⑥ 유저 2026-08-12 — the Add Layer entrance.
void main() {
  Future<EditorSessionManager> pump(
    WidgetTester tester, {
    Size window = const Size(1700, 900),
  }) async {
    await tester.binding.setSurfaceSize(window);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    return tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;
  }

  Future<void> openAddMenu(WidgetTester tester) async {
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-toolbar-add-layer-button')),
    );
    await tester.pumpAndSettle();
  }

  // 🗣️유저 2026-12-24 (I-228-Q1): 「레이어추가의 오른쪽 펼치기버튼 없애고,
  // 기존 새 레이어 버튼의 동작을 레이어 추가 펼치기버튼으로 교체. 그거누르면
  // 무슨 레이어 추가할지 정하는식으로」. ↩️⑥: the press made an animation
  // layer.
  testWidgets('🎯the ＋ makes nothing: it opens the kinds, under it, and one '
      'chosen is added', (tester) async {
    final session = await pump(tester);
    expect(
      tester
          .appIconButton(
            find.byKey(
              const ValueKey<String>('timeline-toolbar-add-layer-button'),
            ),
          )
          .iconColor,
      AppColors.addGlyph(enabled: true),
      reason: 'a ＋ still (`add_glyph_accent_test`)',
    );
    final before = session.layers.length;
    await openAddMenu(tester);
    expect(session.layers, hasLength(before));

    final opener = tester.getRect(
      find.byKey(const ValueKey<String>('timeline-toolbar-add-layer-button')),
    );
    final row = find.byKey(const ValueKey<String>('add-layer-kind-image'));
    expect(
      (tester.getRect(row).left - opener.left).abs(),
      lessThan(opener.width),
      reason: 'at the button, not at the pill\'s head',
    );

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(session.layers, hasLength(before + 1));
    expect(session.activeLayer!.kind, LayerKind.image);
  });

  for (final (screen, window) in const [
    ('a phone', Size(502, 1092)),
    ('an upright iPad mini', Size(744, 1133)),
  ]) {
    testWidgets('on $screen every row it opens stands on the screen', (
      tester,
    ) async {
      await pump(tester, window: window);
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('timeline-toolbar-add-layer-button')),
      );
      await tester.pumpAndSettle();
      await openAddMenu(tester);

      final rows = find.byWidgetPredicate(
        (widget) => switch (widget.key) {
          ValueKey<String>(:final value) => value.startsWith('add-layer-'),
          _ => false,
        },
      );
      expect(
        rows,
        findsNWidgets(addLayerKinds.length + 4),
        reason: 'the kinds, and the attach rows after them',
      );
      for (final found in rows.evaluate()) {
        final row = tester.getRect(find.byWidget(found.widget));
        expect(
          (Offset.zero & window).intersect(row),
          row,
          reason: '${found.widget.key}',
        );
      }
    });
  }

  testWidgets('its key still adds an ANIMATION layer, whatever is selected, '
      'and opens nothing', (tester) async {
    // ⑥ 유저: 「레이어 +버튼, 선택된 레이어 기준이아니라 애니메이션레이어 생성.」
    final session = await pump(tester);
    await useAnicelKeys(tester);
    session.layerStack.addLayerOfKind(LayerKind.se);
    await tester.pumpAndSettle();
    expect(session.activeLayer!.kind, LayerKind.se);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();

    expect(session.activeLayer!.kind, LayerKind.animation);
    expect(
      find.byKey(const ValueKey<String>('add-layer-kind-animation')),
      findsNothing,
    );
  });

  testWidgets('「같은 종류로」 is GONE from the menu', (tester) async {
    // 유저: 「레이어 +에 있는 현재 선택한 레이어로 생성 삭제. 필요없음. 묻지마.」
    await pump(tester);
    await openAddMenu(tester);
    expect(
      find.byKey(const ValueKey<String>('add-layer-kind-same')),
      findsNothing,
    );
  });

  testWidgets('EVERY kind entry wears its own icon, from the ONE table', (
    tester,
  ) async {
    // 유저: 「레이어 생성, 아이콘이 있고없고 그러는데, 다 아이콘 앞에 붙임」.
    // Three carried a hand-picked glyph and the rest carried none, which is
    // how the menu came to disagree with the rail it creates rows for.
    await pump(tester);
    await openAddMenu(tester);

    for (final (key, kind) in const [
      ('animation', LayerKind.animation),
      ('storyboard', LayerKind.storyboard),
      ('image', LayerKind.image),
      ('se', LayerKind.se),
      ('instruction', LayerKind.instruction),
      ('adjustment', LayerKind.adjustment),
      ('folder', LayerKind.folder),
    ]) {
      final entry = find.byKey(ValueKey<String>('add-layer-kind-$key'));
      expect(entry, findsOneWidget, reason: '$key must be offered');
      expect(
        find.descendant(of: entry, matching: find.byIcon(layerKindIcon(kind))),
        findsOneWidget,
        reason: '$key must wear the same glyph its ROW wears',
      );
      expect(
        find.descendant(
          of: entry,
          matching: find.text(layerKindDisplayName(kind)),
        ),
        findsOneWidget,
        reason: '$key must say the name its ROW says',
      );
    }
  });

  // add-layer-menu-kind-name-copy: the Add menu kept a kind → `tlKind*`
  // switch of its own beside [layerKindDisplayName]. The two answered alike,
  // so nothing a user could see was wrong — and a kind added to one would
  // have been missing from the other. A copy that agrees today passes every
  // behaviour test, so the pin is who READS the table.
  test('⛔the name of a kind is asked of ONE function — no surface keeps a '
      'table of its own', () {
    final readers = [
      for (final file in dartFilesUnder('lib/src/ui'))
        if (file.readAsStringSync().contains('.tlKindAnimation')) libPath(file),
    ];
    // ↩️The one reader was `layerKindDisplayName` itself, in
    // layer_label_controls.dart. It asks `LayerKindWords.labelFor` now — the
    // table moved beside the other names the models own, because the
    // shortcut list composes 「새 레이어: 애니메이션」 in a GIVEN language
    // and cannot import a timeline widget's file for a word (I-40,
    // 2026-10-08). Still one reader, and the function is still the door
    // every surface uses.
    expect(readers, ['lib/src/ui/text/model_vocabulary.dart']);
    expect(
      File(
        'lib/src/ui/timeline/layer_label_controls.dart',
      ).readAsStringSync(),
      matches(
        RegExp(
          r'String layerKindDisplayName\(LayerKind kind\) =>\s+'
          r'kind\.labelFor\(AppText\.language\);',
        ),
      ),
    );
  });
}
