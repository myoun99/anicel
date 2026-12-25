import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_frame_count_settings.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/ruler_marker.dart' show RulerMarkerColor;
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/dialogs/rename_layer_dialog.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart'
    show CelPixelVerb;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/input/value_control_pointers.dart'
    show pointerDragTookAStep;
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart'
    show editorActionLabel;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/ruler_marker_palette.dart'
    show rulerMarkerRibbon;
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/a_row_by_its_name.dart';
import '../../helpers/wait_window.dart' show theStepUnderWayLands;
import '../../helpers/a_session_of_painted_rows.dart'
    show paint, standUpTheCanvasOn;
import '../../helpers/named_finders.dart';
import '../../helpers/settings_flyout.dart' show hoverFlyoutRow;
import '../../helpers/timeline_host.dart';
import 'timeline_cell_probe.dart';

/// 🗣️I-188 (유저 2026-12-02): 「우클릭 기능 슬슬 도입. 컨셉은 여전히 우클릭에
/// 있는 버튼은 비 마우스사용자 … 펜이나 터치온리 사용자도 가능한 동작이어야함
/// … 레이어에도 동일하게 … 프레임도 마찬가지 … 우클릭 말고도
/// 길게누르기로도 통일작동하게」 — on the TIMELINE: a cell and a row's head,
/// right-clicked or held, open their noun's menu. The answers on the card:
/// Q1 a 「거기에 서고 선택을 풀고, 그것의 메뉴」 · Q2 a (알약 전체, the shared
/// buttons on top, no headings, no row the shared Edit already does).
void main() {
  Future<EditorSessionManager> pumpTwoRows(WidgetTester tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    session.layerStack.addLayerOfKind(LayerKind.animation);
    session.selectLayer(session.requireActiveCut.layers.first.id);
    await pumpTimelineHostOn(tester, session, sharedPill: true);
    return session;
  }

  testWidgets('a right-click on a cell opens the frame\'s menu: the shared '
      'pill\'s buttons, the frame\'s own list, then its pill\'s buttons', (
    tester,
  ) async {
    final session = await pumpTwoRows(tester);
    final row = session.activeLayerId!.value;
    final shared = _sharedActions(tester);
    final nameList = await _nameCellRows(tester, 'timeline-frame-menu-button');
    expect(shared, hasLength(11), reason: '⛔premise: the pill is drawn');
    expect(nameList, isNotEmpty, reason: '⛔premise');

    await _rightClick(tester, timelineCellCenter(tester, row, 3));

    final rows = _menuRows(tester);
    final keys = [for (final item in rows) item.keyValue];
    expect(keys.take(shared.length), shared);
    // 🗣️I-188 ① (유저 2026-12-03): 「프레임 자동생성 … 세션설정에
    // 해당하잖아? 이런건 없애고싶음」 — the list's 프레임 자동 생성 (F-732) is
    // a setting, and stays in the 「프레임」 button's list alone.
    const theSetting = 'auto-frame-toggle-button';
    expect(
      nameList.map((item) => item.keyValue),
      contains(theSetting),
      reason: '⛔premise: the button\'s list holds it',
    );
    expect(keys.sublist(shared.length, keys.length - 8), [
      for (final item in nameList)
        if (item.keyValue != theSetting) item.keyValue,
    ]);
    expect(
      nameList.map((item) => item.keyValue),
      contains('strip-leading-zeros-button'),
      reason: 'I-206: 이름 앞자리 0 제거, a row of the 「프레임」 list (12-10)',
    );
    // 🗣️I-188-Q5 (유저 2026-12-03): 「셋 다 넣는다」 — push and pull end
    // it, two rows at the bottom.
    expect(keys.skip(keys.length - 8), [
      'new-frame-button',
      'blank-exposure-button',
      'toggle-mark-one-button',
      'toggle-mark-button',
      // I-186: the pill's marker button, its colours one level down.
      'block-marker-button',
      'press-menu-commas',
      'push-blocks-button',
      'pull-blocks-button',
    ]);
    expect(
      _headings(tester),
      isEmpty,
      reason: '「애초에 항목이름 안띄우도록」 (I-188-Q2)',
    );
    // It stood where it was pressed.
    expect(session.currentFrameIndex, 3);
  });

  testWidgets('a touch held on a cell inside the selection opens the menu '
      'and keeps the selection — and the hand let go after it is no tap', (
    tester,
  ) async {
    final session = await pumpTwoRows(tester);
    final row = session.activeLayerId!.value;
    await _sweep(tester, row, from: 1, to: 4);
    final band = session.frameRangeSelection.value;
    expect(band, isNotNull, reason: '⛔premise: the sweep selected');

    final hand = await tester.startGesture(
      timelineCellCenter(tester, row, 2),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump();
    expect(_menuRows(tester), isNotEmpty, reason: 'held, it opened');
    expect(session.frameRangeSelection.value, band);

    await hand.up();
    await tester.pumpAndSettle();
    // A tap here lets the selection go (「클릭하고 떼면 뭐든 비우게」): the
    // menu took the press, so this release is none.
    expect(session.frameRangeSelection.value, band);
    expect(_menuRows(tester), isNotEmpty, reason: 'and it stays open');
  });

  testWidgets('a right-click outside the selection stands there and lets '
      'the selection go', (tester) async {
    final session = await pumpTwoRows(tester);
    final row = session.activeLayerId!.value;
    await _sweep(tester, row, from: 1, to: 3);
    expect(session.frameRangeSelection.value, isNotNull, reason: '⛔premise');

    await _rightClick(tester, timelineCellCenter(tester, row, 6));

    expect(_menuRows(tester), isNotEmpty);
    expect(session.frameRangeSelection.value, isNull);
    expect(session.currentFrameIndex, 6);
  });

  // 🗣️F-709 (유저 2026-12-15): 「버튼안의 제스처만 인식하도록」.
  // 🗣️F-709 (유저 2026-12-15): 「같은 버튼 안에만 길게 있어야」 — a cell is the
  // button, whoever's the finger is: the edit drag's where one finger
  // draws (결정 10), the scroll's where it does anything else.
  // 🐛(card a-finger-dragged-off-its-cell-still-opens-the-frame-menu, 검증
  // 12-17 갤탭): under 넘기기 the scroll's finger opened the menu.
  for (final (oneFinger, settings) in [
    ('그리기', AppInputSettings.testCorpusBaseline),
    ('넘기기', const AppInputSettings()),
  ]) {
    group('one finger set to $oneFinger', () {
      setUp(() => AppInput.settings.value = settings);

      /// A finger held [frame]'s cell 2 px short of the next and crept 4 px
      /// over into it — on [y], or the cell row's own.
      Future<void> creepFrom(
        WidgetTester tester,
        String row,
        int frame, {
        double? y,
      }) async {
        final here = timelineCellCenter(tester, row, frame);
        final edge =
            (here.dx + timelineCellCenter(tester, row, frame + 1).dx) / 2;
        final hand = await tester.startGesture(
          Offset(edge - 2, y ?? here.dy),
          kind: PointerDeviceKind.touch,
        );
        await hand.moveBy(const Offset(4, 0));
        await tester.pump(
          kLongPressTimeout + const Duration(milliseconds: 50),
        );
        await tester.pump();
        expect(_menuRows(tester), isEmpty);
        await hand.up();
        await tester.pumpAndSettle();
      }

      testWidgets('🎯a touch held on a cell that crept into the next opens '
          'no menu', (tester) async {
        final session = await pumpTwoRows(tester);
        await creepFrom(tester, session.activeLayerId!.value, 2);
      });

      testWidgets('…but one that stirred inside its cell opens it', (
        tester,
      ) async {
        final session = await pumpTwoRows(tester);
        final hand = await tester.startGesture(
          timelineCellCenter(tester, session.activeLayerId!.value, 2),
          kind: PointerDeviceKind.touch,
        );
        await hand.moveBy(const Offset(3, 0));
        await tester.pump(
          kLongPressTimeout + const Duration(milliseconds: 50),
        );
        await tester.pump();
        expect(_menuRows(tester), isNotEmpty);
        await hand.up();
        await tester.pumpAndSettle();
      });

      testWidgets('…nor on a lane\'s cell', (tester) async {
        final session = await pumpTwoRows(tester);
        final position = await _openPosition(tester, session);
        await creepFrom(
          tester,
          session.activeLayerId!.value,
          4,
          y: tester.getCenter(_laneCells(position)).dy,
        );
      });

      testWidgets('🎯a finger dragged along the row slower than a long '
          'press, and rested, opens no menu', (tester) async {
        final session = await pumpTwoRows(tester);
        final hand = await tester.startGesture(
          timelineCellCenter(tester, session.activeLayerId!.value, 3),
          kind: PointerDeviceKind.touch,
        );
        for (var step = 0; step < 9; step += 1) {
          if (step < 6) {
            await hand.moveBy(const Offset(50, 0));
          }
          await tester.pump(kLongPressTimeout ~/ 5);
          expect(_menuRows(tester), isEmpty, reason: 'at step $step');
        }
        await hand.up();
        await tester.pumpAndSettle();
        expect(_menuRows(tester), isEmpty);
      });
    });
  }

  testWidgets('🎯under 넘기기, a finger that pulled the frames and rested '
      'on the cell the sheet carried under it opens no menu — the pull took '
      'it', (tester) async {
    AppInput.settings.value = const AppInputSettings();
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    await pumpTimelineHostOn(
      tester,
      session,
      pixelsPerFrame: 80,
      sharedPill: true,
    );
    final row = session.activeLayerId!.value;
    final before = timelineCellCenter(tester, row, 6);

    final hand = await tester.startGesture(
      before,
      kind: PointerDeviceKind.touch,
    );
    for (var step = 0; step < 6; step += 1) {
      await hand.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 20));
    }
    final carried = timelineCellCenter(tester, row, 6).dx;
    expect(carried, lessThan(before.dx), reason: '⛔전제: the sheet moved');
    expect(
      (carried - (before.dx - 60)).abs(),
      lessThan(40),
      reason: '⛔전제: cell 6 still under the finger',
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump();
    expect(_menuRows(tester), isEmpty);
    await hand.up();
    await tester.pumpAndSettle();
  });

  // 🗣️F-506 (유저 2026-10-29): 「두손가락 터치로 타임라인줌변경도
  // 가능하게」 — fingers that land together are one gesture (PEN-12 #4), and
  // no finger of it is a press held for a menu.

  /// Two fingers landed on [at] and held past the long-press time, moved
  /// [by] apart at each of six steps a sixth of it — slower than a long
  /// press, as the 검증 hand's (12-17: 1.5 s).
  Future<void> holdTwoFingers(
    WidgetTester tester,
    List<Offset> at, {
    double by = 0,
  }) async {
    final fingers = [
      for (final (index, place) in at.indexed)
        await tester.startGesture(
          place,
          kind: PointerDeviceKind.touch,
          pointer: 30 + index,
        ),
    ];
    for (var step = 0; step < 6; step += 1) {
      await fingers[0].moveBy(Offset(-by, 0));
      await fingers[1].moveBy(Offset(by, 0));
      await tester.pump(kLongPressTimeout ~/ 4);
    }
    expect(_menuRows(tester), isEmpty);
    for (final finger in fingers) {
      await finger.up();
    }
    await tester.pumpAndSettle();
    expect(_menuRows(tester), isEmpty);
    expect(
      [for (final (index, _) in at.indexed) pointerDragTookAStep(30 + index)],
      [false, false],
      reason: 'lifted, the fingers are no one\'s drag',
    );
  }

  testWidgets('🎯two fingers pinching on the cells slower than a long press '
      'open no menu — the pinch took them (F-506)', (tester) async {
    final session = await pumpTwoRows(tester);
    final row = session.activeLayerId!.value;
    await holdTwoFingers(tester, [
      timelineCellCenter(tester, row, 2),
      timelineCellCenter(tester, row, 6),
    ], by: 2);
  });

  testWidgets('two fingers resting on the cells past a long press open no '
      'menu either', (tester) async {
    final session = await pumpTwoRows(tester);
    final row = session.activeLayerId!.value;
    await holdTwoFingers(tester, [
      timelineCellCenter(tester, row, 2),
      timelineCellCenter(tester, row, 6),
    ]);
  });

  testWidgets('two fingers held on the rows\' heads open no menu — the layer '
      'area\'s pull is the same one gesture', (tester) async {
    final session = await pumpTwoRows(tester);
    final layers = session.requireActiveCut.layers;
    await holdTwoFingers(tester, [
      for (final row in [layers.first, layers.last])
        tester.getCenter(
          theNameOf(find.named('timeline-layer-row-${row.id}')),
        ),
    ]);
  });

  testWidgets('a held mouse opens it too; a hand that travelled does not', (
    tester,
  ) async {
    final session = await pumpTwoRows(tester);
    final row = session.activeLayerId!.value;

    final travelled = await tester.startGesture(
      timelineCellCenter(tester, row, 2),
      kind: PointerDeviceKind.touch,
    );
    await travelled.moveBy(const Offset(0, 30));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump();
    expect(_menuRows(tester), isEmpty, reason: 'past a tap, no menu');
    await travelled.up();
    await tester.pumpAndSettle();

    final mouse = await tester.startGesture(
      timelineCellCenter(tester, row, 2),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump();
    expect(_menuRows(tester), isNotEmpty);
    await mouse.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a right-click on a row\'s head opens the layer\'s menu, '
      'without the rename the shared Edit already does — and Edit renames '
      'THAT row', (tester) async {
    final session = await pumpTwoRows(tester);
    final other = session.requireActiveCut.layers.last;
    expect(other.id, isNot(session.activeLayerId), reason: '⛔premise');
    final shared = _sharedActions(tester);
    final nameList = await _nameCellRows(tester, 'timeline-layer-menu-button');
    final renames = [
      for (final item in nameList)
        if (item.shortcuts.contains(EditorActionIds.layerRename))
          item.keyValue,
    ];
    expect(
      renames,
      isNotEmpty,
      reason: '⛔premise: the layer button lists its rename',
    );

    await _rightClick(
      tester,
      tester.getCenter(theNameOf(find.named('timeline-layer-row-${other.id}'))),
    );

    final keys = [for (final item in _menuRows(tester)) item.keyValue];
    expect(keys.take(shared.length), shared);
    expect(keys.sublist(shared.length), [
      for (final item in nameList)
        if (!renames.contains(item.keyValue)) item.keyValue,
      'timeline-toolbar-add-layer-button',
    ]);
    expect(
      nameList.map((item) => item.keyValue),
      contains('layer-color-button'),
      reason: 'a-row-shows-in-one-colour: a row of the 「레이어」 list (12-20)',
    );
    expect(session.activeLayerId, other.id);
    expect(session.rowSelection.value, [LayerRowAddress(other.id)]);

    await tester.tap(_menuRow('shared-edit-button'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<RenameLayerDialog>(find.byType(RenameLayerDialog))
          .initialName,
      other.name,
    );
  });

  // 🗣️I-188 (유저 2026-12-03): 「우클릭하고 작업이 끝나면 선택범위
  // 돌릴수있나? … 아무것도 안하고 창 끝내도 풀리도록 … 규칙은 최대한
  // 단순하면좋음」 — and Q7 「모든 우클릭 메뉴에 같은 규칙으로 하자」. 🗣️F-676
  // (유저 2026-12-09): 「우클릭 시 앱이 만든 선택범위만 지우도록. 즉 유저가
  // 레이어 여러개 선택하고 우클릭하고 끝나면 선택범위 안사라지게」.
  group('🗣️I-188 · F-676: a menu closed lets go the selection its press '
      'made, keeps the one it was opened inside, and the row stood on '
      'stays', () {
    // A drawing row the hand does not stand on — one a copy and a delete
    // take (the camera row is neither's).
    Future<Layer> rightClickAnotherDrawingRow(
      WidgetTester tester,
      EditorSessionManager session,
    ) async {
      final other = session.requireActiveCut.layers.firstWhere(
        (layer) =>
            layer.kind == LayerKind.animation &&
            layer.id != session.activeLayerId,
      );
      await _rightClick(
        tester,
        tester.getCenter(
          theNameOf(find.named('timeline-layer-row-${other.id}')),
        ),
      );
      expect(
        session.rowSelection.value,
        [LayerRowAddress(other.id)],
        reason: '⛔premise: the press selected its row',
      );
      return other;
    }

    testWidgets('🎯a row\'s menu, copy chosen', (tester) async {
      final session = await pumpTwoRows(tester);
      final other = await rightClickAnotherDrawingRow(tester, session);

      await tester.tap(_menuRow('shared-copy-button'));
      await tester.pumpAndSettle();
      expect(_menuRows(tester), isEmpty, reason: '⛔premise: it closed');
      expect(session.rowSelection.value, isEmpty);
      expect(session.activeLayerId, other.id);
    });

    testWidgets('🎯a frame band\'s menu, opened inside the band and closed '
        'with nothing chosen, leaves the band', (tester) async {
      final session = await pumpTwoRows(tester);
      final row = session.activeLayerId!.value;
      await _sweep(tester, row, from: 1, to: 4);
      final band = session.frameRangeSelection.value;
      await _rightClick(tester, timelineCellCenter(tester, row, 2));
      expect(
        session.frameRangeSelection.value,
        allOf(isNotNull, band),
        reason: '⛔premise: a press inside the band keeps it',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_menuRows(tester), isEmpty, reason: '⛔premise: it closed');
      expect(session.frameRangeSelection.value, band);
      expect(session.activeLayerId!.value, row);
    });

    testWidgets('🎯rows the hand selected, one of them right-clicked — the '
        'menu closed leaves them all', (tester) async {
      final session = await pumpTwoRows(tester);
      final drawn = [
        for (final layer in session.requireActiveCut.layers)
          if (layer.kind == LayerKind.animation) LayerRowAddress(layer.id),
      ];
      session.rowSelectionVerbs
        ..beginRowSelection(drawn.first)
        ..updateRowSelectionOver(drawn, 1)
        ..endRowSelection();
      await tester.pumpAndSettle();
      expect(session.rowSelection.value, drawn, reason: '⛔premise');

      await _rightClick(
        tester,
        tester.getCenter(
          theNameOf(find.named('timeline-layer-row-${drawn.last.layerId}')),
        ),
      );
      expect(_menuRows(tester), isNotEmpty, reason: '⛔premise: it opened');
      expect(session.rowSelection.value, drawn, reason: '⛔premise: kept');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_menuRows(tester), isEmpty, reason: '⛔premise: it closed');
      expect(session.rowSelection.value, drawn);
    });

    // 검증/서피스 12-15 on the F-676 card: the user's first words were
    // 「레이어나 블록 우클릭」.
    Future<(EditorSessionManager, List<LayerRowAddress>)> blockOnFirstRow(
      WidgetTester tester,
    ) async {
      final session = await pumpTwoRows(tester);
      session
        ..selectFrameIndex(2)
        ..createDrawingAtCurrentFrame();
      final drawn = [
        for (final layer in session.requireActiveCut.layers)
          if (layer.kind == LayerKind.animation) LayerRowAddress(layer.id),
      ];
      expect(
        drawn.first.layerId,
        session.activeLayerId,
        reason: '⛔premise: the block is on the first drawing row',
      );
      return (session, drawn);
    }

    Future<void> rightClickTheBlockAndClose(
      WidgetTester tester,
      EditorSessionManager session,
      List<TimelineRowAddress> rowsWhileOpen,
    ) async {
      await _rightClick(
        tester,
        timelineCellCenter(tester, session.activeLayerId!.value, 2),
      );
      expect(_menuRows(tester), isNotEmpty, reason: '⛔premise: it opened');
      expect(session.currentFrameIndex, 2, reason: '⛔premise');
      expect(session.rowSelection.value, rowsWhileOpen, reason: 'while open');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_menuRows(tester), isEmpty, reason: '⛔premise: it closed');
    }

    testWidgets('🎯rows the hand selected, a block on one of them '
        'right-clicked — inside them: the menu closed leaves them all', (
      tester,
    ) async {
      final (session, drawn) = await blockOnFirstRow(tester);
      session.rowSelectionVerbs
        ..beginRowSelection(drawn.first)
        ..updateRowSelectionOver(drawn, 1)
        ..endRowSelection();
      await tester.pumpAndSettle();
      expect(session.rowSelection.value, drawn, reason: '⛔premise');

      await rightClickTheBlockAndClose(tester, session, drawn);

      expect(session.rowSelection.value, drawn);
    });

    testWidgets('🎯a row the hand selected, a block on another row '
        'right-clicked — the press lets it go, the menu closed gives it '
        'back', (tester) async {
      final (session, drawn) = await blockOnFirstRow(tester);
      session.rowSelectionVerbs
        ..beginRowSelection(drawn.last)
        ..endRowSelection();
      await tester.pumpAndSettle();
      expect(session.rowSelection.value, [drawn.last], reason: '⛔premise');

      await rightClickTheBlockAndClose(tester, session, const []);

      expect(session.rowSelection.value, [drawn.last]);
    });

    // A pen's hold is its right-click (I-188 「우클릭 또는 꾹」) — but a
    // pen's down lets a selection go before any hold is known (R5 #12, the
    // range layer): the menu opens on what the PRESS found, and what comes
    // back is that. ↩️Till 12-15 it opened on what the down left: rows
    // picked and a block on one of them held, the menu stood with none —
    // the mouse's stood with them all (검증/서피스 12-15, the F-676 card).
    for (final inside in [true, false]) {
      testWidgets('🎯a pen held on a block ${inside ? 'on' : 'off'} the rows '
          'the hand selected — its menu stands as the mouse\'s, and the '
          'menu closed gives them back', (tester) async {
        final (session, drawn) = await blockOnFirstRow(tester);
        final picked = inside ? drawn : [drawn.last];
        session.rowSelectionVerbs
          ..beginRowSelection(picked.first)
          ..updateRowSelectionOver(drawn, picked.length - 1)
          ..endRowSelection();
        await tester.pumpAndSettle();
        expect(session.rowSelection.value, picked, reason: '⛔premise');

        final pen = await tester.startGesture(
          timelineCellCenter(tester, session.activeLayerId!.value, 2),
          kind: PointerDeviceKind.stylus,
        );
        await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
        await tester.pump();
        await pen.up();
        await tester.pumpAndSettle();
        expect(_menuRows(tester), isNotEmpty, reason: '⛔premise: it opened');
        expect(
          session.rowSelection.value,
          inside ? drawn : const <TimelineRowAddress>[],
          reason: 'while open, as a right-click leaves them',
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(_menuRows(tester), isEmpty, reason: '⛔premise: it closed');

        expect(session.rowSelection.value, picked);
      });
    }

    testWidgets('🎯a delete that asks first takes the rows it asked about — '
        'the selection goes once the window is answered', (tester) async {
      final session = await pumpTwoRows(tester);
      final other = await rightClickAnotherDrawingRow(tester, session);
      await tester.tap(_menuRow('shared-delete-button'));
      await tester.pumpAndSettle();
      expect(
        session.rowSelection.value,
        [LayerRowAddress(other.id)],
        reason: 'the window still asks about it',
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('delete-layer-confirm-button')),
      );
      await tester.pumpAndSettle();
      expect(
        session.requireActiveCut.layers.map((layer) => layer.id),
        isNot(contains(other.id)),
      );
      expect(session.rowSelection.value, isEmpty);
    });
  });

  testWidgets('a held press on a row\'s button is the button\'s', (
    tester,
  ) async {
    final session = await pumpTwoRows(tester);
    final row = session.activeLayerId!.value;

    final hand = await tester.startGesture(
      tester.getCenter(find.named('timeline-layer-visibility-$row')),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump();
    expect(_menuRows(tester), isEmpty);
    await hand.up();
    await tester.pumpAndSettle();
  });

  // A row's lanes are rows too: a lane's cell is a frame's, its head a
  // row's (both panels draw the same lane rows).
  testWidgets('a right-click on a lane\'s cell opens the menu a cell does, '
      'standing on that lane there', (tester) async {
    final session = await pumpTwoRows(tester);
    final layer = session.activeLayerId!;
    final cellMenu = await _menuKeysOn(
      tester,
      timelineCellCenter(tester, layer.value, 3),
    );
    expect(cellMenu, contains('pull-blocks-button'), reason: '⛔premise');
    final position = await _openPosition(tester, session);

    await _rightClick(
      tester,
      Offset(
        timelineCellCenter(tester, layer.value, 5).dx,
        tester.getCenter(_laneCells(position)).dy,
      ),
    );

    expect([for (final item in _menuRows(tester)) item.keyValue], cellMenu);
    expect(session.currentRow, position);
    expect(session.currentFrameIndex, 5);
  });

  testWidgets('a right-click on a lane\'s head opens the menu its row\'s head '
      'does, standing on that lane and selecting it', (tester) async {
    final session = await pumpTwoRows(tester);
    final layer = session.activeLayerId!;
    final headMenu = await _menuKeysOn(
      tester,
      tester.getCenter(theNameOf(find.named('timeline-layer-row-$layer'))),
    );
    expect(headMenu, isNotEmpty, reason: '⛔premise');
    final position = await _openPosition(tester, session);

    await _rightClick(tester, tester.getCenter(theNameOf(_laneHead(position))));

    expect([for (final item in _menuRows(tester)) item.keyValue], headMenu);
    expect(session.currentRow, position);
    expect(session.rowSelection.value, [position]);
  });

  // 🗣️I-188-Q5 (유저 2026-12-03): 「셋 다 넣는다」 — the frame pill's push
  // and pull, and the shared pill's 색 편집 ▸.
  testWidgets('🎯push from the frame\'s menu is the pill\'s push: lit as the '
      'button is, and it shoves what the button shoves', (tester) async {
    final session = await pumpTwoRows(tester);
    final row = session.activeLayerId!.value;
    session.selectFrameIndex(2);
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    final twin = EditorSessionManager(
      initialProject: session.repository.requireProject(),
    );
    addTearDown(twin.dispose);
    twin.selectLayer(session.activeLayerId!);
    twin.selectFrameIndex(2);
    twin.blockShift.pushBlocks(1);
    final pill = tester.widget<AppIconButton>(
      find.byWidgetPredicate(
        (widget) =>
            widget is AppIconButton && widget.keyValue == 'push-blocks-button',
        skipOffstage: false,
      ),
    );

    await _rightClick(tester, timelineCellCenter(tester, row, 2));
    final push = _menuRows(tester).singleWhere(
      (item) => item.keyValue == 'push-blocks-button',
    );
    expect(push.enabled, pill.onPressed != null);
    expect(push.enabled, isTrue, reason: 'LIVENESS: there is a block to push');
    expect(push.label, pill.tooltip);
    expect(push.shortcuts, pill.shortcuts);
    await tester.tap(_menuRow('push-blocks-button'));
    await tester.pumpAndSettle();

    Map<int, int?> blocks(EditorSessionManager of) => {
      for (final MapEntry(:key, :value) in of.activeLayer!.timeline.entries)
        key: value.length,
    };
    expect(blocks(session), blocks(twin));
    expect(blocks(session), isNot(blocks(session..undo())), reason: 'moved');
  });

  // 🗣️I-186 (유저 2026-12-08, on the latest code): 「블록 우클릭시 있는
  // 블록마커버튼의 아이콘 색이 없는데 이건 어쩔수없는 한계인지? 프레임알약의
  // 마커랑 통일한거맞나? 정해진 색 보이도록」.
  testWidgets('🎯the marker row of the frame\'s menu wears the colour its '
      'caret picked, as the pill\'s button does', (tester) async {
    final session = await pumpTwoRows(tester);
    final row = session.activeLayerId!.value;
    session.selectFrameIndex(2);
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    final picked = AppFrameCountSettings.settings.value.blockMarkerColor;

    await _rightClick(tester, timelineCellCenter(tester, row, 2));
    final marker = _menuRows(tester).singleWhere(
      (item) => item.keyValue == 'block-marker-button',
    );
    expect(marker.enabled, isTrue, reason: '⛔premise: a written cell');

    Color? glyph() => tester
        .widget<Icon>(
          find.descendant(
            of: _menuRow('block-marker-button'),
            matching: find.byIcon(Icons.bookmark),
          ),
        )
        .color;
    expect(glyph(), rulerMarkerRibbon(picked));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // Dark, it greys as its peers do — the pill button's law.
    await _rightClick(tester, timelineCellCenter(tester, row, 6));
    expect(
      _menuRows(tester)
          .singleWhere((item) => item.keyValue == 'block-marker-button')
          .enabled,
      isFalse,
      reason: '⛔premise: an empty cell',
    );
    expect(glyph(), isNot(rulerMarkerRibbon(picked)));
  });

  // 🗣️F-670-Q1 (유저 2026-12-09): 「최종적으로 우클릭에서 칸 나누자. 마커
  // 버튼 왼쪽이 마커 찎는거고 오른쪽 누르면 리스트열려서 찍을 색 고르게?
  // 프레임알약이랑 완전통일이란느낌」.
  testWidgets('🎯the marker row of the frame\'s menu is split as the pill\'s '
      'button and caret are: its body lays the marker, its end opens the '
      'colours to pick from', (tester) async {
    final session = await pumpTwoRows(tester);
    final row = session.activeLayerId!;
    session.selectFrameIndex(2);
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    final settings = AppFrameCountSettings.settings.value;
    addTearDown(() => AppFrameCountSettings.settings.value = settings);
    final picked = settings.blockMarkerColor;
    final other = RulerMarkerColor.values.firstWhere((c) => c != picked);
    final opener = find.byKey(
      const ValueKey<String>('block-marker-button-opener'),
    );
    final colours = find.byKey(
      ValueKey<String>('block-marker-color-${other.name}'),
    );

    // Its end: the colours open, and the one picked lays no marker.
    await _rightClick(tester, timelineCellCenter(tester, row.value, 2));
    await tester.tap(opener);
    await tester.pumpAndSettle();
    expect(colours, findsOneWidget, reason: 'the end opened the colours');
    await tester.tap(colours);
    await tester.pumpAndSettle();
    expect(_menuRows(tester), isEmpty, reason: '⛔premise: the pick closed it');
    expect(
      AppFrameCountSettings.settings.value.blockMarkerColor,
      other,
      reason: 'the colour the button lays, picked as on the pill',
    );
    expect(
      session.layerMarks.timelinePanel.markerAt(row, 2),
      isNull,
      reason: 'picking a colour lays nothing',
    );

    // Its body: the marker, in the colour picked, and the menu gone.
    await _rightClick(tester, timelineCellCenter(tester, row.value, 2));
    await tester.tap(
      find.descendant(
        of: _menuRow('block-marker-button'),
        matching: find.text(
          editorActionLabel(EditorActionIds.frameBlockMarker),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_menuRows(tester), isEmpty, reason: 'the press closed the menu');
    expect(session.layerMarks.timelinePanel.markerAt(row, 2)?.color, other);
    expect(colours, findsNothing, reason: 'and opened no colours');

    // Dark, its end goes dark with it, as the pill's caret does.
    await _rightClick(tester, timelineCellCenter(tester, row.value, 6));
    expect(
      _menuRows(tester)
          .singleWhere((item) => item.keyValue == 'block-marker-button')
          .enabled,
      isFalse,
      reason: '⛔premise: an empty cell',
    );
    await tester.tap(opener);
    await tester.pumpAndSettle();
    expect(colours, findsNothing);
  });

  /// A row whose cel at 0 holds a drawing, under the editing stack the
  /// canvas hands the pixel verbs — what lights 색 편집 ▸ — with the cel's
  /// press menu open and the colour edit list one level down.
  Future<EditorSessionManager> openTheColourLevel(WidgetTester tester) async {
    final session = await pumpTwoRows(tester);
    session.selectFrameIndex(0);
    session.createDrawingAtCurrentFrame();
    final row = session.activeLayer!;
    final cel = row.timeline[0]!.frameId!;
    standUpTheCanvasOn(
      session,
      session.brushFrameKeyForCut(session.requireActiveCut, row.id, cel),
    );
    paint(session, row.id, cel, 200);
    await tester.pumpAndSettle();
    await _rightClick(tester, timelineCellCenter(tester, row.id.value, 0));
    final head = _menuRows(tester).singleWhere(
      (item) => item.keyValue == 'shared-colour-edit-button',
    );
    expect(head.enabled, isTrue, reason: '⛔premise: a drawing to recolour');
    await hoverFlyoutRow(tester, 'shared-colour-edit-button');
    return session;
  }

  /// 2치화's preview ring, on the level, turned on.
  Future<void> previewBinarize(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    final ring = find.byKey(
      ValueKey<String>(
        '${pixelVerbActionIdFor(CelPixelVerb.binarize)}-preview',
      ),
    );
    await tester.ensureVisible(ring);
    await tester.tap(ring);
    await tester.pumpAndSettle();
    expect(
      session.pixelVerbPreview.verb,
      CelPixelVerb.binarize,
      reason: '⛔premise: the level draws its rows\' knobs',
    );
  }

  testWidgets('🎯the shared 색 편집 ▸ opens its list one level down, with no '
      'heading — and the level gone with nothing chosen takes its preview', (
    tester,
  ) async {
    final session = await openTheColourLevel(tester);

    expect(
      find.byKey(const ValueKey<String>('shared-replace-colour-button')),
      findsOneWidget,
      reason: 'the list, one level down',
    );
    expect(
      find.text(AppText.strings.tlSharedColourEdit),
      findsOneWidget,
      reason: 'its name is the row\'s alone — no heading over the list '
          '(「애초에 항목이름 안띄우도록」, I-188-Q2)',
    );

    // The pointer gone to another row: the level is the list's window
    // (🗣️I-164: 「그 색 편집 앵커창 나가면 사라짐」).
    await previewBinarize(tester, session);
    await hoverFlyoutRow(tester, 'new-frame-button');
    expect(
      find.byKey(const ValueKey<String>('shared-replace-colour-button')),
      findsNothing,
      reason: '⛔premise: the level went',
    );
    expect(_menuRows(tester), isNotEmpty, reason: '⛔premise: the list stays');
    expect(session.pixelVerbPreview.verb, isNull);

    // The list closed with the level up.
    await hoverFlyoutRow(tester, 'shared-colour-edit-button');
    await previewBinarize(tester, session);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_menuRows(tester), isEmpty, reason: '⛔premise: it closed');
    expect(session.pixelVerbPreview.verb, isNull);
  });

  testWidgets('🎯a row chosen on the level lands what its preview showed, '
      'and the preview ends where it lands', (tester) async {
    final session = await openTheColourLevel(tester);
    await previewBinarize(tester, session);
    CelPixelVerb? atTheLanding;
    void landed() => atTheLanding ??= session.pixelVerbPreview.verb;
    session.historyManager.addListener(landed);
    addTearDown(() => session.historyManager.removeListener(landed));

    await tester.tap(
      find.byKey(const ValueKey<String>('shared-binarize-button')),
    );
    await tester.pumpAndSettle();
    await theStepUnderWayLands(tester);

    expect(_menuRows(tester), isEmpty, reason: '⛔premise: the pick closed it');
    expect(
      atTheLanding,
      CelPixelVerb.binarize,
      reason: 'still shown as the pixels landed — the level closing with a '
          'row chosen is no dismissal (I-164)',
    );
    expect(session.pixelVerbPreview.verb, isNull);
  });

  testWidgets('a 색 편집 ▸ that may not open is dark and holds no list', (
    tester,
  ) async {
    final session = await pumpTwoRows(tester);
    await _rightClick(
      tester,
      timelineCellCenter(tester, session.activeLayerId!.value, 0),
    );
    final head = _menuRows(tester).singleWhere(
      (item) => item.keyValue == 'shared-colour-edit-button',
    );
    expect(head.enabled, isFalse, reason: 'no drawing to recolour');
    expect(head.submenuBuilder, isNull);
  });
}

/// The keys of the menu a right-click at [at] opens, the menu closed after.
Future<List<String>> _menuKeysOn(WidgetTester tester, Offset at) async {
  await _rightClick(tester, at);
  final keys = [for (final item in _menuRows(tester)) item.keyValue];
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  return keys;
}

/// The active row's Position lane, its lanes and their group opened.
Future<LaneRowAddress> _openPosition(
  WidgetTester tester,
  EditorSessionManager session,
) async {
  final layer = session.activeLayerId!;
  final position = LaneRowAddress(layer, 'position');
  session.layerSwitches.toggleLayerLanes(layer);
  await tester.pumpAndSettle();
  if (_laneCells(position).evaluate().isEmpty) {
    await tester.tap(
      find.named('timeline-lane-group-toggle-$layer-transform-group'),
    );
    await tester.pumpAndSettle();
  }
  expect(_laneCells(position), findsOneWidget, reason: '⛔premise: drawn');
  return position;
}

Finder _laneCells(LaneRowAddress lane) => find.byKey(
  ValueKey<String>('timeline-lane-range-layer-${lane.layerId}-${lane.laneId}'),
);

Finder _laneHead(LaneRowAddress lane) => find.byKey(
  ValueKey<String>('timeline-lane-stand-cell-${lane.layerId}-${lane.laneId}'),
);

/// ⚠️The mouse taken away after: a test has one mouse, and a hover after
/// the click would be a second one (`hoverFlyoutRow`).
Future<void> _rightClick(WidgetTester tester, Offset at) async {
  final hand = await tester.startGesture(
    at,
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await tester.pump();
  await hand.up();
  await hand.removePointer();
  await tester.pumpAndSettle();
}

/// A mouse sweep along [row]'s cells, [from] to [to].
Future<void> _sweep(
  WidgetTester tester,
  String row, {
  required int from,
  required int to,
}) async {
  final hand = await tester.startGesture(
    timelineCellCenter(tester, row, from),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  for (var frame = from + 1; frame <= to; frame += 1) {
    await hand.moveTo(timelineCellCenter(tester, row, frame));
    await tester.pump();
  }
  await hand.up();
  await tester.pumpAndSettle();
}

/// The open menu's rows, top to bottom.
List<PanelFlyoutItem> _menuRows(WidgetTester tester) => [
  for (final item in tester.widgetList<PopupMenuItem<PanelFlyoutItem>>(
    find.byType(PopupMenuItem<PanelFlyoutItem>),
  ))
    ?item.value,
];

/// The open menu's headings — the rows with no item behind them.
List<Widget> _headings(WidgetTester tester) => [
  for (final item in tester.widgetList<PopupMenuItem<PanelFlyoutItem>>(
    find.byType(PopupMenuItem<PanelFlyoutItem>),
  ))
    if (item.value == null) item,
];

Finder _menuRow(String key) => find.byWidgetPredicate(
  (widget) =>
      widget is PopupMenuItem<PanelFlyoutItem> &&
      widget.key == ValueKey<String>(key),
);

/// The keys of the buttons the shared pill draws, in order — the press
/// menu's first rows, its 색 편집 ▸ the last of them (🗣️I-188-Q5: 「셋 다
/// 넣는다」; ↩️the approved drawing had left that door out).
List<String> _sharedActions(WidgetTester tester) => [
  for (final button in tester.widgetList<AppIconButton>(
    find.descendant(
      of: find.byKey(const ValueKey<String>('timeline-toolbar-shared-group')),
      matching: find.byType(AppIconButton),
      skipOffstage: false,
    ),
  ))
    button.keyValue,
];

/// The rows the name cell [buttonKey] opens — opened by a tap and closed
/// again.
Future<List<PanelFlyoutItem>> _nameCellRows(
  WidgetTester tester,
  String buttonKey,
) async {
  await tester.tap(find.byKey(ValueKey<String>(buttonKey)));
  await tester.pumpAndSettle();
  final rows = _menuRows(tester);
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  expect(_menuRows(tester), isEmpty, reason: '⛔premise: it closed');
  return rows;
}
