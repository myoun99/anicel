import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/models/pixel_verb_settings.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart'
    show CelPixelVerb;
import 'package:anicel/src/ui/brush/tool_glyph.dart';
import 'package:anicel/src/ui/dialogs/app_progress_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart'
    show editorActionLabel;
import 'package:anicel/src/ui/widgets/field_slider.dart';
import '../helpers/a_move_lands.dart';
import '../helpers/app_icon_button_probe.dart';
import '../helpers/app_shortcuts.dart';
import '../helpers/number_pad_keyboard.dart';
import '../helpers/shared_pill.dart';
import '../helpers/wait_window.dart'
    show expectOneBar, watchTheBar, windowBehind, windowBehindTheTap;

/// 유저 2026-08-27, 실기: 「지금 아직도 캔버스에 반영안되고 블록도 반영안되는데」
/// + 「버튼 자체도 블록에 따라 활성화 비활성화 제대로 갱신 안되고있어」.
///
/// The pixel verbs landed with the LADDER pinned — which cel a press touches —
/// and nothing at all pinning whether the answer ever reaches the screen.
///
/// ⚠️Only ONE of these guards a fix. The tint test does: it goes red the
/// moment the clear stops crossing the store's detector. The button test
/// guards a law that already holds —
/// `bar_buttons_follow_the_playhead_test` enumerates the bar and pins
/// that every button answers DURING a scrub, but its assertion is that the
/// WHOLE map changed, which one stale button cannot break. This names these
/// two so that it can.
void main() {
  /// A project whose drawing rows have cels on frames 0-2 and NOTHING after,
  /// so stepping the playhead crosses a real 「그림 있음 → 없음」 edge.
  Project projectWithEarlyCels() {
    final base = createDefaultProject();
    final track = base.tracks.first;
    final cut = track.cuts.first;
    final drawn = [
      for (final layer in cut.layers)
        if (layer.frames.isEmpty)
          layer.copyWith(
            frames: [
              for (var i = 0; i < 3; i++)
                Frame(
                  id: FrameId('${layer.id.value}-cel-$i'),
                  duration: 1,
                ),
            ],
            timeline: {
              for (var i = 0; i < 3; i++)
                i: TimelineExposure.drawing(
                  FrameId('${layer.id.value}-cel-$i'),
                  length: 1,
                ),
            },
          )
        else
          layer,
    ];
    return base.copyWith(
      tracks: [
        track.copyWith(cuts: [cut.copyWith(layers: drawn)]),
      ],
    );
  }

  Future<EditorSessionManager> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: projectWithEarlyCels())),
    );
    await tester.pumpAndSettle();
    await openSharedPill(tester);
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    // 🚨REAL INK, not just a declared frame. A pixel verb is gated on the cel
    // having a drawing in it — a frame existing was never the same question —
    // so a fixture that only declared frames measures the empty answer and
    // calls it the ladder.
    final cut = session.requireActiveCut;
    const side = defaultCelTileSize;
    final pixels = Uint8List(side * side * 4);
    for (var i = 3; i < pixels.length; i += 4) {
      pixels[i] = 0xFF;
    }
    for (final layer in session.layers) {
      for (final frame in layer.frames) {
        session.renderCaches.brushFrameStore.storeBakedSurface(
          session.brushFrameKeyForCut(cut, layer.id, PictureId.first(frame.id)),
          BitmapSurface(
            canvasSize: cut.canvasSize,
            tileSize: side,
            tiles: {
              TileCoord(x: 0, y: 0): BitmapTile(
                size: side,
                pixels: pixels,
              ),
            },
          ),
        );
      }
    }
    await tester.pump();
    return session;
  }

  /// Whether the button as MOUNTED is pressable. ⛔Not `canRunPixelVerb` —
  /// that getter was always right; a stale button means nobody re-read it, so
  /// asserting the getter asserts the half that cannot break.
  ///
  /// The key rides on the button's face (`AppIconButtonFace`), the same handle
  /// `bar_buttons_follow_the_playhead_test` enumerates by.
  bool buttonEnabled(WidgetTester tester, String key) =>
      tester.appIconButton(find.byKey(ValueKey<String>(key))).onPressed !=
      null;

  /// Presses the 색 편집 head, scrolled into view first: the bar is a strip
  /// that scrolls once the shared pill outgrows the panel, and the head sits
  /// at its far end (I-18's 자동 이름 지정 took the last of this window's
  /// room).
  Future<void> pressTheHead(WidgetTester tester) async {
    final head = find.byKey(
      const ValueKey<String>('shared-colour-edit-button'),
    );
    await tester.ensureVisible(head);
    await tester.pumpAndSettle();
    await tester.tap(head);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'the 색 편집 head answers DURING a scrub — the bar\'s own law, '
    'named for the verbs behind it',
    (tester) async {
      final session = await pump(tester);
      final row = session.layers.firstWhere(
        (l) => layerAcceptsBrushInput(l) && l.frames.isNotEmpty,
      );
      session.selectLayer(row.id);
      session.selectFrameIndex(0);
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);
      expect(
        buttonEnabled(tester, 'shared-colour-edit-button'),
        isTrue,
        reason: 'standing on a cel, so there is something to recolour',
      );

      // ⛔A SCRUB, not a committed seek, and no selection touched. A bar that
      // snaps on release 「was showing the wrong answer until then」 — that is
      // measured in the playhead file, nine of twenty-five buttons deep.
      session.frameScrub.scrubFrameIndex(8);
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);
      expect(
        buttonEnabled(tester, 'shared-colour-edit-button'),
        isFalse,
        reason: 'no drawing on this block — dim without anyone touching a '
            'selection',
      );

      // And back, so this cannot pass by simply never enabling.
      session.selectFrameIndex(0);
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);
      expect(buttonEnabled(tester, 'shared-colour-edit-button'), isTrue);
    },
  );

  testWidgets(
    'the 색 편집 head opens a popover holding every pixel verb',
    (tester) async {
      final session = await pump(tester);
      final row = session.layers.firstWhere(
        (l) => layerAcceptsBrushInput(l) && l.frames.isNotEmpty,
      );
      session.selectLayer(row.id);
      session.selectFrameIndex(0);
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);

      // ⛔The head itself runs nothing — 색 편집 is a category, so a press
      // that also did one of the verbs would be one button answering two
      // questions. It opens, and the verbs are inside.
      await pressTheHead(tester);

      for (final key in [
        // The retired buttons' own key strings, kept — so a test aimed at
        // them only gains a menu-open tap.
        'shared-replace-colour-button',
        // I-235.
        'shared-replace-target-colour-button',
        'shared-clear-pixels-button',
        'shared-delete-colour-button',
        'shared-keep-colour-button',
        // I-13.
        'shared-binarize-button',
      ]) {
        expect(
          find.byKey(ValueKey<String>(key)),
          findsOneWidget,
          reason: '$key must live in the 색 편집 popover',
        );
      }
    },
  );

  testWidgets(
    '🗣️F-645: the colour convert wears the fill\'s bucket WITH its bar, '
    'pouring left — 「아래에 막대가 있는 버전의 채우기 아이콘 … 방향도 '
    '왼쪽으로」',
    (tester) async {
      final session = await pump(tester);
      final row = session.layers.firstWhere(
        (l) => layerAcceptsBrushInput(l) && l.frames.isNotEmpty,
      );
      session.selectLayer(row.id);
      session.selectFrameIndex(0);
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);

      await pressTheHead(tester);
      expect(
        find.descendant(
          of: find.byKey(
            const ValueKey<String>('shared-replace-colour-button'),
          ),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is FillGlyphIcon && widget.glyph == FillGlyph.withBar,
          ),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'every colour edit row is an action and prints its key — 유저 '
    '2026-09-13: 「그 외 같이있는 버튼들도 다 숏컷 지정가능하게 등록」',
    (tester) async {
      final session = await pump(tester);
      final row = session.layers.firstWhere(
        (l) => layerAcceptsBrushInput(l) && l.frames.isNotEmpty,
      );
      session.selectLayer(row.id);
      session.selectFrameIndex(0);
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);

      // Clear Pixels ships Backspace on the registry's keys; the others are
      // bound here the way the shortcut list binds them.
      await useAnicelKeys(tester);
      final bindings = appShortcuts(tester);
      for (final (id, key) in const [
        (EditorActionIds.editReplaceColour, LogicalKeyboardKey.digit7),
        (EditorActionIds.editDeleteColour, LogicalKeyboardKey.digit8),
        (EditorActionIds.editKeepColour, LogicalKeyboardKey.digit9),
        (EditorActionIds.editBinarize, LogicalKeyboardKey.digit6),
        (EditorActionIds.editReplaceTargetColour, LogicalKeyboardKey.digit5),
      ]) {
        bindings.setActivators(id, [SingleActivator(key)]);
      }
      await tester.pumpAndSettle();

      await pressTheHead(tester);
      for (final (row, keys) in const [
        ('shared-replace-colour-button', '7'),
        ('shared-clear-pixels-button', 'Backspace'),
        ('shared-delete-colour-button', '8'),
        ('shared-keep-colour-button', '9'),
        ('shared-binarize-button', '6'),
        ('shared-replace-target-colour-button', '5'),
      ]) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey<String>(row)),
            matching: find.text(keys),
          ),
          findsOneWidget,
          reason: row,
        );
      }
    },
  );

  testWidgets(
    '🗣️I-19: Backspace is 「픽셀 비우기」 — 「백스페이스는 색변환의 픽셀비우기」',
    (tester) async {
      /// One 픽셀 비우기 on the inked cel under the playhead, pressed by
      /// [press], read back through what the app itself asks afterwards.
      Future<({bool undoable, bool drawn, bool headLit})> clearBy(
        Future<void> Function() press,
      ) async {
        // A different root first: HomePage pumped again keeps its session,
        // and the second press would start from the first one's result.
        await tester.pumpWidget(const SizedBox.shrink());
        final session = await pump(tester);
        final row = session.layers.firstWhere(
          (l) => layerAcceptsBrushInput(l) && l.frames.isNotEmpty,
        );
        session.selectLayer(row.id);
        // ⚠️Frame 1, not 0. The workspace opens frame 0's cel before [pump]
        // inks the store, so a clear there reads the blank surface the
        // coordinator already holds and changes nothing — and two presses
        // that change nothing agree (the trap `pixel_verbs_test`'s
        // `inkThroughCoordinator` names). A cel first opened AFTER the ink
        // seeds from it.
        session.selectFrameIndex(1);
        await tester.pumpAndSettle();
        await theMoveLands(tester, session);
        final key = session.brushFrameKeyForCut(
          session.requireActiveCut,
          row.id,
          PictureId.first(session.selectedFrame!.id),
        );
        expect(buttonEnabled(tester, 'shared-colour-edit-button'), isTrue);
        expect(session.canUndo, isFalse);

        await windowBehind(tester, press);

        return (
          undoable: session.canUndo,
          drawn: session.renderCaches.brushFrameStore.celHasRenderableContent(
            key,
          ),
          headLit: buttonEnabled(tester, 'shared-colour-edit-button'),
        );
      }

      final byItem = await clearBy(() async {
        await pressTheHead(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('shared-clear-pixels-button')),
        );
      });
      expect(
        byItem.undoable,
        isTrue,
        reason: 'the item ran an edit — or the parity below is two no-ops '
            'agreeing',
      );
      // ⛔`undoable` alone let two no-ops agree: a clear that found nothing
      // under it still lands its command. The cel must actually be empty.
      expect(
        byItem.drawn,
        isFalse,
        reason: 'the item emptied the cel under the playhead',
      );

      final byKey = await clearBy(
        () => tester.sendKeyEvent(LogicalKeyboardKey.backspace),
      );
      expect(byKey, byItem, reason: 'the key does what the item does');
    },
  );

  /// Empties the cel under the playhead the way the user does: the 색 편집
  /// head, then 픽셀 비우기 inside it.
  Future<AppProgressDialog?> clearPixelsFromTheHead(WidgetTester tester) =>
      windowBehind(tester, () async {
        await pressTheHead(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('shared-clear-pixels-button')),
        );
      });

  testWidgets(
    'F-75: a seek from a cel emptied in place to a drawn one lights the 색 '
    '편집 head again — 유저: 「프레임 1을 색변환의 색삭제 누르고 프레임2로 '
    '이동하면 색변환버튼이 비활성화 된 상태임」',
    (tester) async {
      final session = await pump(tester);
      final row = session.layers.firstWhere(
        (l) => layerAcceptsBrushInput(l) && l.frames.isNotEmpty,
      );
      session.selectLayer(row.id);
      // ⚠️Frame 1, not 0. The workspace opens frame 0's cel before [pump]
      // inks the store, so 픽셀 비우기 there reads the blank surface the
      // coordinator already holds and changes nothing — the trap
      // `pixel_verbs_test`'s `inkThroughCoordinator` names. A cel first
      // opened AFTER the ink seeds from it.
      session.selectFrameIndex(1);
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);
      await clearPixelsFromTheHead(tester);
      expect(
        buttonEnabled(tester, 'shared-colour-edit-button'),
        isFalse,
        reason: 'the cel under the playhead is empty now',
      );

      // A COMMITTED seek to the next cel — drawn, and equal to the emptied
      // one on every other gate the bar shows.
      session.selectFrameIndex(2);
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);

      expect(buttonEnabled(tester, 'shared-colour-edit-button'), isTrue);
    },
  );

  testWidgets(
    'F-75: the storyboard bar\'s 색 편집 head follows the same seek',
    (tester) async {
      final session = await pump(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
      );
      await tester.pumpAndSettle();
      final row = session.layers.firstWhere(
        (l) => layerAcceptsBrushInput(l) && l.frames.isNotEmpty,
      );
      session.selectLayer(row.id);
      // Frame 1 for the timeline case's reason above.
      session.selectGlobalFrame(1);
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);
      expect(
        buttonEnabled(tester, 'shared-colour-edit-button'),
        isTrue,
        reason: 'fixture: the storyboard bar stands on a drawn cel',
      );
      await clearPixelsFromTheHead(tester);
      expect(buttonEnabled(tester, 'shared-colour-edit-button'), isFalse);

      session.selectGlobalFrame(2);
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);

      expect(buttonEnabled(tester, 'shared-colour-edit-button'), isTrue);
    },
  );

  testWidgets(
    '픽셀 비우기 moves the block tint\'s revision and the block reads empty '
    '— 유저: 「블록도 반영안되는데」',
    (tester) async {
      final session = await pump(tester);
      final row = session.layers.firstWhere(
        (l) => layerAcceptsBrushInput(l) && l.frames.isNotEmpty,
      );
      session.selectLayer(row.id);
      // Frame 1 for the timeline case's reason above.
      session.selectFrameIndex(1);
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);
      final layer = session.layers.firstWhere((l) => l.id == row.id);
      expect(session.layerStack.celHasContentForLayer(layer, 1), isTrue);
      final before = session.layerStack.celTintRevision.value;

      await clearPixelsFromTheHead(tester);

      // 🚨A cleared cel keeps its all-transparent tiles (undo walks the tiles
      // that exist), so a detector asking whether the store HOLDS a surface
      // never crossed and the block went on saying 「그려짐」. It asks
      // `celHasRenderableContent` now, which counts ink — and that crossing
      // is the tint's ONLY pixel event since F-166 (the per-edit signal that
      // stood in for it repainted every row after every stroke).
      expect(session.layerStack.celHasContentForLayer(layer, 1), isFalse);
      expect(
        session.layerStack.celTintRevision.value,
        greaterThan(before),
        reason: 'the block cannot re-ask 「이 칸에 그림이 있나」 if its own '
            'revision never moves',
      );
    },
  );

  /// Stands on the first drawn row's frame 1 (the timeline case's reason
  /// above) and answers whether its cel holds ink.
  Future<bool Function()> standOnAnInkedCel(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    final row = session.layers.firstWhere(
      (l) => layerAcceptsBrushInput(l) && l.frames.isNotEmpty,
    );
    session.selectLayer(row.id);
    session.selectFrameIndex(1);
    await tester.pumpAndSettle();
    await theMoveLands(tester, session);
    final key = session.brushFrameKeyForCut(
      session.requireActiveCut,
      row.id,
      PictureId.first(session.selectedFrame!.id),
    );
    return () =>
        session.renderCaches.brushFrameStore.celHasRenderableContent(key);
  }

  const undo = ValueKey<String>('undo-button');
  const redo = ValueKey<String>('redo-button');

  testWidgets(
    '🗣️F-566: 픽셀 비우기 on the one cel you stand on is taken at once — 「대상이 '
    '한 블록이면 안띄움」 — and so are its undo and redo',
    (tester) async {
      final session = await pump(tester);
      final drawn = await standOnAnInkedCel(tester, session);

      expect(await clearPixelsFromTheHead(tester), isNull);
      expect(drawn(), isFalse, reason: 'the step was taken');

      expect(await windowBehindTheTap(tester, undo), isNull);
      expect(drawn(), isTrue);
      expect(await windowBehindTheTap(tester, redo), isNull);
      expect(drawn(), isFalse);
    },
  );

  testWidgets(
    '🗣️F-551 · F-566: 픽셀 비우기 over a range of two blocks stands behind the '
    'wait window under its own name — 「대상이 여러블록일때만 띄우도록」 — and '
    'so do its undo and redo (F-566-Q1 「처음 실행을 따른다」)',
    (tester) async {
      final session = await pump(tester);
      final drawn = await standOnAnInkedCel(tester, session);
      final row = session.activeLayerId!;
      final cut = session.requireActiveCut;
      final second = session.brushFrameKeyForCut(
        cut,
        row,
        PictureId.first(FrameId('${row.value}-cel-2')),
      );
      bool bothDrawn() =>
          drawn() &&
          session.renderCaches.brushFrameStore.celHasRenderableContent(second);
      // Frames 1 and 2 of the row stood on: two blocks.
      session.frameRangeSelection.value = TimelineFrameRangeSelection(
        layerId: row,
        startIndex: 1,
        endIndexExclusive: 3,
      );
      await tester.pumpAndSettle();
      expect(bothDrawn(), isTrue, reason: '⛔fixture');

      final cleared = await clearPixelsFromTheHead(tester);
      expect(
        (cleared?.windowKey, cleared?.title),
        (
          const ValueKey<String>('work-progress-dialog'),
          editorActionLabel(EditorActionIds.editClearPixels),
        ),
      );
      expect(drawn(), isFalse, reason: 'the step it stood over was taken');

      final undone = await windowBehindTheTap(tester, undo);
      expect(undone?.title, cleared?.title);
      expect(bothDrawn(), isTrue);

      final redone = await windowBehindTheTap(tester, redo);
      expect(redone?.title, cleared?.title);
      expect(drawn(), isFalse);
    },
  );

  testWidgets(
    '🗣️F-615: the window over 픽셀 비우기 across blocks tells how many of its '
    'cels are done — 「대상 프레임 수에 맞춰서 몇퍼센트인지 표시」 — and so do '
    'its undo and its redo',
    (tester) async {
      final session = await pump(tester);
      await standOnAnInkedCel(tester, session);
      final row = session.activeLayerId!;
      // Frames 0 to 2 of the row stood on: three blocks.
      session.frameRangeSelection.value = TimelineFrameRangeSelection(
        layerId: row,
        startIndex: 0,
        endIndexExclusive: 3,
      );
      await tester.pumpAndSettle();
      expect(session.pixelVerbs.pixelVerbCellKeys(), hasLength(3));

      for (final press in [
        () => clearPixelsFromTheHead(tester),
        () => windowBehindTheTap(tester, undo),
        () => windowBehindTheTap(tester, redo),
      ]) {
        final told = watchTheBar(tester);
        expect(await press(), isNotNull);
        expectOneBar(told, [1 / 3, 2 / 3, 1]);
      }
    },
  );

  testWidgets(
    '🗣️F-615: the window over 픽셀 위 붙여넣기 across blocks tells how many of '
    'its cels are done too — 「말한것들은 다른 진행창뜨는거에 다 통일적용」',
    (tester) async {
      final session = await pump(tester);
      await standOnAnInkedCel(tester, session);
      session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
      session.frameRangeSelection.value = TimelineFrameRangeSelection(
        layerId: session.activeLayerId!,
        startIndex: 0,
        endIndexExclusive: 3,
      );
      await tester.pumpAndSettle();
      expect(
        session.pixelVerbs.pixelClipboardVerbCels(
          PixelClipboardVerb.pasteAbove,
        ),
        hasLength(3),
        reason: '⛔premise: three blocks',
      );

      final told = watchTheBar(tester);
      final window = await windowBehind(tester, () async {
        await pressTheHead(tester);
        await tester.tap(
          find.byKey(
            const ValueKey<String>('shared-paste-pixels-above-button'),
          ),
        );
      });
      expect(window, isNotNull);
      expectOneBar(told, [1 / 3, 2 / 3, 1]);
    },
  );

  testWidgets(
    'F-551: the window is what a step stood behind, not which verb it was — '
    'the same 픽셀 비우기 taken with no window is undone at once',
    (tester) async {
      final session = await pump(tester);
      final drawn = await standOnAnInkedCel(tester, session);

      session.pixelVerbs.pixelVerbStep(CelPixelVerb.clearPixels).step();
      await tester.pumpAndSettle();
      expect(drawn(), isFalse, reason: '⛔fixture: the verb ran');

      expect(await windowBehindTheTap(tester, undo), isNull);
      expect(drawn(), isTrue, reason: 'and the undo was taken');
    },
  );

  /// 🗣️I-13 (유저 2026-09-11, 10-16): 2치화's row and the colour verbs'
  /// rows carry the value they run with at their end — 「버튼 안에 공간을
  /// 두개로 나눠서」: the name runs, the knob turns.
  testWidgets(
    '🚨I-13: a knob in the 색 편집 list turns without running its row or '
    'closing the list — and the row\'s name then runs it',
    (tester) async {
      addTearDown(
        () => PixelVerbSettings.settings.value = const PixelVerbSettings(),
      );
      final session = await pump(tester);
      final row = session.layers.firstWhere(
        (l) => layerAcceptsBrushInput(l) && l.frames.isNotEmpty,
      );
      session.selectLayer(row.id);
      // Frame 1 for the timeline case's reason above.
      session.selectFrameIndex(1);
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);
      expect(session.canUndo, isFalse, reason: '⛔fixture');

      await pressTheHead(tester);
      final binarize = find.byKey(
        const ValueKey<String>('shared-binarize-button'),
      );
      final cut = find.byKey(const ValueKey<String>('shared-binarize-cut'));
      expect(cut, findsOneWidget, reason: 'the cut stands in 2치화\'s row');
      for (final reach in [
        'shared-delete-colour-tolerance',
        'shared-keep-colour-tolerance',
      ]) {
        expect(
          find.byKey(ValueKey<String>(reach)),
          findsOneWidget,
          reason: 'each colour verb carries its own reach',
        );
      }
      // 🗣️I-13-Q5 (유저 2026-10-17): 「손잡이도 0~255 로」 — every byte is a
      // step of each knob, on the scale fx 「색 제거」 has, and the bar
      // reads the byte.
      for (final (knob, lowest) in [
        ('shared-binarize-cut', PixelVerbSettings.lowestBinarizeThreshold),
        ('shared-delete-colour-tolerance', 0),
        ('shared-keep-colour-tolerance', 0),
      ]) {
        final bar = tester.widget<FieldSlider>(
          find.byKey(ValueKey<String>(knob)),
        );
        expect(
          (bar.min, bar.max, bar.divisions),
          (lowest.toDouble(), 255.0, 255 - lowest),
          reason: knob,
        );
      }
      expect(
        find.descendant(of: cut, matching: find.text('128')),
        findsOneWidget,
        reason: 'the cut at rest reads its byte',
      );

      await tester.drag(cut, const Offset(-30, 0));
      await tester.pumpAndSettle();
      expect(
        PixelVerbSettings.settings.value.binarizeThreshold,
        lessThan(128),
        reason: 'the knob turned the setting',
      );
      expect(session.canUndo, isFalse, reason: 'turning it ran nothing');
      expect(binarize, findsOneWidget, reason: 'and the list stayed open');

      await tester.drag(cut, const Offset(-1000, 0));
      await tester.pumpAndSettle();
      expect(
        PixelVerbSettings.settings.value.binarizeThreshold,
        PixelVerbSettings.lowestBinarizeThreshold,
        reason: 'the knob stops where the cut does — at 0 the paper would '
            'turn into drawing',
      );

      await tester.tapAt(tester.getRect(cut).centerLeft + const Offset(4, 0));
      await tester.pumpAndSettle();
      expect(session.canUndo, isFalse, reason: 'a click on it is its own');
      expect(binarize, findsOneWidget);

      await windowBehind(
        tester,
        () => tester.tapAt(tester.getTopLeft(binarize) + const Offset(24, 16)),
      );
      expect(session.canUndo, isTrue, reason: 'the row\'s name runs 2치화');
      expect(binarize, findsNothing, reason: 'and closes the list');
    },
  );

  /// 🗣️F-643 (유저 2026-12-03): 「색버튼의 색삭제 남기기 2치화 이런것도
  /// 더블클릭시 넘버패드 공용창뜨게. 그러면 막대 좀 더 작아도 되니 더
  /// 작게」.
  testWidgets(
    '🗣️F-643: a double click in a 색 편집 bar types its byte on the shared '
    'number pad, running nothing — and each bar is the least that writes '
    'its number whole',
    (tester) async {
      addTearDown(
        () => PixelVerbSettings.settings.value = const PixelVerbSettings(),
      );
      final session = await pump(tester);
      final row = session.layers.firstWhere(
        (l) => layerAcceptsBrushInput(l) && l.frames.isNotEmpty,
      );
      session.selectLayer(row.id);
      session.selectFrameIndex(1);
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);
      await pressTheHead(tester);

      for (final knob in [
        'shared-binarize-cut',
        'shared-delete-colour-tolerance',
        'shared-keep-colour-tolerance',
      ]) {
        final bar = find.byKey(ValueKey<String>(knob));
        final least = tester
            .widget<FieldSlider>(bar)
            .narrowestIn(tester.element(bar));
        expect(tester.getSize(bar).width, moreOrLessEquals(least), reason: knob);
        expect(least, lessThan(56), reason: '↩️56 until F-643 — $knob');
      }

      final cut = find.byKey(const ValueKey<String>('shared-binarize-cut'));
      for (var click = 0; click < 2; click += 1) {
        await tester.tap(cut);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump();
      expect(theNumberPadsNumber, findsOneWidget, reason: 'the pad opened');
      await openThePadsKeyboard(tester);
      await tester.enterText(
        find.byKey(const ValueKey<String>('field-slider-type-input')),
        '100',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(PixelVerbSettings.settings.value.binarizeThreshold, 100);
      expect(session.canUndo, isFalse, reason: 'typing it ran nothing');
    },
  );
}
