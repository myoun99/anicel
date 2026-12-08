import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/cel_text_tool_harness.dart';

/// 🗣️I-193 (유저 2026-12-04): 「캔버스알약에서 캔버스용지색/페이스트보드색/
/// 배경색 바꾸는 컬러휠창에 … 리셋버튼 추가. 색 기본상태로 초기화하는것」 —
/// the real app, each of the pill's three planes: moved off its default and
/// written, its window's 「초기화」 writes the default the model states, and
/// the plane there. 관제 12-04: 「기본값은 이미 정해진 설정 기본값을 읽어라.
/// 새로 적지 마라」 — so the expectation reads the model's constant too.
typedef _Plane = ({
  String swatch,
  int theDefault,
  (int, bool) Function(Project) written,
});

void main() {
  final planes = <_Plane>[
    (
      swatch: 'canvas-paper-color-button',
      theDefault: ProjectBackground.defaultPaperArgb,
      written: (project) => (project.background.argb, project.background.none),
    ),
    (
      swatch: 'canvas-pasteboard-color-button',
      theDefault: defaultProjectPasteboardArgb,
      written: (project) => (project.pasteboardArgb, project.pasteboardNone),
    ),
    (
      swatch: 'canvas-backdrop-color-button',
      theDefault: defaultProjectBackdropArgb,
      written: (project) => (project.backdropArgb, project.backdropNone),
    ),
  ];

  for (final plane in planes) {
    testWidgets('${plane.swatch}: moved off its default and taken away, its '
        'window\'s 「초기화」 puts the default back, and the plane there', (
      tester,
    ) async {
      await pumpTextToolApp(tester);
      final session = sessionOf(tester);
      (int, bool) written() =>
          plane.written(session.repository.requireProject());
      Finder key(String value) => find.byKey(ValueKey<String>(value));
      Future<void> openTheSwatch() async {
        await tester.tap(key(plane.swatch));
        await tester.pumpAndSettle();
      }

      Future<void> closeTheWindow() async {
        await tester.tap(key('color-picker-popup-dismiss-field'));
        await tester.pumpAndSettle();
      }

      // Another colour, typed and written, then 「없음」 in a window of its
      // own: as far from the default as it goes.
      await openTheSwatch();
      await tester.tap(key('color-status-hex'));
      await tester.pumpAndSettle();
      await tester.enterText(key('color-status-hex-input'), '336699');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await closeTheWindow();
      await openTheSwatch();
      await tester.tap(key('color-picker-none'));
      await tester.pumpAndSettle();
      await closeTheWindow();
      expect(written().$1, isNot(plane.theDefault), reason: '⛔premise');
      expect(written().$2, isTrue, reason: '⛔premise: absent');

      await openTheSwatch();
      await tester.tap(key('color-picker-reset'));
      await tester.pumpAndSettle();
      await closeTheWindow();

      expect(written(), (plane.theDefault, false));
    });
  }
}
