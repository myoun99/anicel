import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/services/straight_rgba_image.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/cut_piece.dart';
import 'package:anicel/src/native/lost_screen.dart';
import 'package:anicel/src/ui/brush/cut_piece_preview.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/cut_piece_slot.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/tool_settings_panel.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import 'package:anicel/src/ui/widgets/field_slider.dart';

import '../helpers/boolean_dot_probe.dart';
import '../helpers/settle_async.dart';
import '../helpers/tool_setting_action_probe.dart';

CutPiece _piece({int scalePercent = 100, bool flipHorizontal = false}) {
  return CutPiece(
    image: BrushStampImage(
      id: 'p',
      width: 40,
      height: 24,
      rgba: Uint8List(40 * 24 * 4),
    ),
    originLeft: 5,
    originTop: 6,
    scalePercent: scalePercent,
    flipHorizontal: flipHorizontal,
  );
}

void main() {
  const stampKey = ValueKey<String>('tool-settings-cut-stamp');
  const grabKey = ValueKey<String>('tool-settings-cut-grab');

  Future<void> pump(
    WidgetTester tester, {
    required CanvasTool tool,
    CutPieceSlot? slot,
    VoidCallback? onPasteAtOrigin,
    VoidCallback? onRegisterAsTip,
    bool cutDeletesSource = false,
    ValueChanged<BrushToolState>? onChanged,
    VoidCallback? onCutWhole,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 720,
            child: ToolSettingsPanel(
              state: BrushToolState.defaults.copyWith(
                tool: tool,
                cutDeletesSource: cutDeletesSource,
              ),
              onChanged: onChanged ?? (_) {},
              fillOptions: const FloodFillOptions(),
              onFillOptionsChanged: (_) {},
              selectionMaskOptions: SelectionMaskOptions.none,
              eyedropperSource: CanvasReadSource.display,
              cutPieceSlot: slot,
              onCutPasteAtOrigin: onPasteAtOrigin,
              onRegisterCutPieceAsTip: onRegisterAsTip,
              onCutWhole: onCutWhole,
            ),
          ),
        ),
      ),
    );
  }

  // 🗣️I-163 (유저 2026-11-05): the cut's sub-tools take the 대상 buttons
  // 표시/레이어 — the control the fill and the eyedropper read through.
  testWidgets('the grab and the whole cut offer the 대상, and a press is the '
      'tool\'s own setting', (tester) async {
    for (final tool in [CanvasTool.cut, CanvasTool.cutWhole]) {
      final changes = <BrushToolState>[];
      await pump(
        tester,
        tool: tool,
        slot: CutPieceSlot(),
        onChanged: changes.add,
      );
      expect(
        find.descendant(
          of: find.byKey(grabKey),
          matching: find.byKey(const ValueKey<String>('cut-source-segments')),
        ),
        findsOneWidget,
        reason: '$tool',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('cut-source-display')),
      );
      await tester.pump();
      expect(changes.single.cutSource, CanvasReadSource.display);
      expect(changes.single.tool, tool, reason: 'the rest stays');
    }
  });

  // 🗣️I-163: 「전체 잘라내기는 즉시 실행이 아니라 옵션 … 아래에 「실행」」.
  testWidgets('the whole cut runs at its 「실행」 — the decision of its '
      'settings — and the outline cut has none', (tester) async {
    var runs = 0;
    const run = ValueKey<String>('cut-whole-run-button');
    await pump(
      tester,
      tool: CanvasTool.cutWhole,
      slot: CutPieceSlot(),
      onCutWhole: () => runs++,
    );
    expect(tester.toolSettingAction(find.byKey(run)).decides, isTrue);
    expect(runs, 0, reason: 'standing on the tool runs nothing');
    await tester.tap(find.byKey(run));
    await tester.pump();
    expect(runs, 1);

    await pump(
      tester,
      tool: CanvasTool.cut,
      slot: CutPieceSlot(),
      onCutWhole: () => runs++,
    );
    expect(find.byKey(run), findsNothing);
  });

  // 🗣️I-90 (유저 2026-10-10): 「올가미잘라내기등 잘라내는 서브도구의
  // 도구설정으로서 원본 삭제 불리언버튼 추가」. ↩️Until then the grab
  // offered no knobs at all; it still offers none of a selection's — it
  // makes no selection, and its mask is hard by law.
  testWidgets('the grab offers 「원본 삭제」, and its switch is the tool\'s '
      'own setting', (tester) async {
    final changes = <BrushToolState>[];
    await pump(
      tester,
      tool: CanvasTool.cut,
      slot: CutPieceSlot(),
      onChanged: changes.add,
    );
    expect(find.byKey(grabKey), findsOneWidget);
    expect(find.byKey(stampKey), findsNothing);
    const toggle = ValueKey<String>('cut-deletes-source-switch');
    expect(
      find.descendant(of: find.byKey(grabKey), matching: find.byKey(toggle)),
      findsOneWidget,
    );
    expect(find.text(AppText.strings.toolCutDeletesSource), findsOneWidget);

    await tester.pressRingIn(find.byKey(toggle));
    await tester.pump();
    expect(changes.single.cutDeletesSource, isTrue);
    expect(changes.single.tool, CanvasTool.cut, reason: 'the rest stays');

    // On, a press turns it off.
    changes.clear();
    await pump(
      tester,
      tool: CanvasTool.cut,
      slot: CutPieceSlot(),
      cutDeletesSource: true,
      onChanged: changes.add,
    );
    await tester.pressRingIn(find.byKey(toggle));
    await tester.pump();
    expect(changes.single.cutDeletesSource, isFalse);
  });

  testWidgets('an empty slot tells you to cut something first', (tester) async {
    await pump(tester, tool: CanvasTool.cutStamp, slot: CutPieceSlot());
    expect(find.byKey(stampKey), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('cut-scale-slider')),
      findsNothing,
    );
  });

  testWidgets('a held piece shows its size and the full knob set', (
    tester,
  ) async {
    final slot = CutPieceSlot()..hold(_piece());
    await pump(tester, tool: CanvasTool.cutStamp, slot: slot);
    expect(find.text('Holding 40×24 px'), findsOneWidget);
    for (final key in const [
      // TS8: ONE paste button. The pair that said Above/Below was spelling
      // a composite order, and the blend control says that now.
      'cut-paste-at-origin-button',
      'cut-flip-horizontal-button',
      'cut-flip-vertical-button',
      'cut-scale-slider',
      'cut-reset-button',
      'cut-register-tip-button',
    ]) {
      expect(find.byKey(ValueKey<String>(key)), findsOneWidget, reason: key);
    }
  });

  // stamp-holding-line-is-hardcoded-english: the one line of this section
  // that did not follow the program language — it is the section's title
  // (`title: null`: the stamp names what it holds), so it cannot just go.
  testWidgets('what it holds is said in the program language', (tester) async {
    final slot = CutPieceSlot()..hold(_piece());
    for (final (language, words) in const [
      (AppLanguage.en, 'Holding 40×24 px'),
      (AppLanguage.ja, '40×24 px を持っています'),
      (AppLanguage.ko, '40×24 px 를 들고 있습니다'),
      (AppLanguage.fr, 'En main : 40×24 px'),
      (AppLanguage.zhHans, '持有 40×24 px'),
    ]) {
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      await pump(tester, tool: CanvasTool.cutStamp, slot: slot);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('cut-stamp-holding')))
            .data,
        words,
        reason: language.name,
      );
    }
  });

  // 🗣️a-stamp-drag-undoes-a-stamp-at-a-time-Q1 (유저 2026-11-19): 「간격 지금
  // 고정이니까 스탬프 도구설정에 간격설정도 두도록」. ↩️It pinned that there
  // was no spacing knob (2026-08-12: 「스페이싱 같은 거 없애고」).
  testWidgets('the drag\'s spacing is set here, on the brush\'s bar, into the '
      'stamp tool\'s own setting — and no jitter', (tester) async {
    final slot = CutPieceSlot()..hold(_piece());
    BrushToolState? written;
    await pump(
      tester,
      tool: CanvasTool.cutStamp,
      slot: slot,
      onChanged: (state) => written = state,
    );
    final bar = tester.widget<FieldSlider>(
      find.byKey(const ValueKey<String>('cut-stamp-spacing-slider')),
    );
    expect(bar.value, 1, reason: 'a whole piece, by default');
    expect(bar.unit, '%');
    bar.onChanged!(2);
    expect(written?.cutStampSpacing, 2);
    expect(written?.spacing, BrushToolState.defaults.spacing);
    expect(find.textContaining('Jitter'), findsNothing);
  });

  testWidgets('flipping poses the held piece without touching its bytes', (
    tester,
  ) async {
    final slot = CutPieceSlot()..hold(_piece());
    final bytes = slot.piece!.image;
    await pump(tester, tool: CanvasTool.cutStamp, slot: slot);
    await tester.tap(
      find.byKey(const ValueKey<String>('cut-flip-horizontal-button')),
    );
    await tester.pump();
    expect(slot.piece!.flipHorizontal, isTrue);
    // The flag moved; the pixels did not. Baking would destroy the
    // original and break undo of a stamp.
    expect(identical(slot.piece!.image, bytes), isTrue);
  });

  // 🗣️F-527 (유저 2026-11-01): 「스탬프는 원본이 아니란 상태를 보여줄필요가
  // 있으니 적용중이면 강조색」.
  for (final (key, flipped) in [
    (
      'cut-flip-horizontal-button',
      (CutPiece piece) => piece.flipHorizontal,
    ),
    ('cut-flip-vertical-button', (CutPiece piece) => piece.flipVertical),
  ]) {
    testWidgets('$key wears the accent while its flip is on, and only then', (
      tester,
    ) async {
      final slot = CutPieceSlot()..hold(_piece());
      await pump(tester, tool: CanvasTool.cutStamp, slot: slot);
      final face = find.byKey(ValueKey<String>(key));
      Color? ground() =>
          (tester.widget<DecoratedBox>(face).decoration as ShapeDecoration)
              .color;

      expect(ground(), AppColors.surface, reason: 'the piece as it was cut');

      await tester.tap(face);
      await tester.pump();
      expect(flipped(slot.piece!), isTrue);
      expect(ground(), AppColors.accent);

      await tester.tap(face);
      await tester.pump();
      expect(flipped(slot.piece!), isFalse);
      expect(ground(), AppColors.surface);

      await tester.tap(face);
      await tester.pump();
      slot.resetPose();
      await tester.pump();
      expect(ground(), AppColors.surface, reason: 'reset clears both flips');
    });
  }

  testWidgets('the stamp\'s flips are the transform\'s buttons', (
    tester,
  ) async {
    final slot = CutPieceSlot()..hold(_piece());
    await pump(tester, tool: CanvasTool.cutStamp, slot: slot);
    final across = tester.toolSettingAction(
      find.byKey(const ValueKey<String>('cut-flip-horizontal-button')),
    );
    final down = tester.toolSettingAction(
      find.byKey(const ValueKey<String>('cut-flip-vertical-button')),
    );
    expect(across.label, AppText.strings.trFlipHorizontal);
    expect(down.label, AppText.strings.trFlipVertical);
    expect(across.glyph, isA<Icon>());
    expect(down.glyph, isA<RotatedBox>());
  });

  testWidgets('Reset is dead until the piece is actually posed', (
    tester,
  ) async {
    final slot = CutPieceSlot()..hold(_piece());
    await pump(tester, tool: CanvasTool.cutStamp, slot: slot);
    final reset = find.byKey(const ValueKey<String>('cut-reset-button'));
    expect(tester.toolSettingAction(reset).onPressed, isNull);

    slot.updatePose(scalePercent: 250);
    await tester.pump();
    expect(tester.toolSettingAction(reset).onPressed, isNotNull);
  });

  testWidgets('Reset clears the size AND both flips in one press', (
    tester,
  ) async {
    // This is why the panel has no separate "original size" button.
    final slot = CutPieceSlot()..hold(_piece());
    await pump(tester, tool: CanvasTool.cutStamp, slot: slot);
    slot.updatePose(
      scalePercent: 300,
      flipHorizontal: true,
      flipVertical: true,
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('cut-reset-button')));
    await tester.pump();
    expect(slot.piece!.isPosed, isFalse);
  });

  testWidgets('the size readout follows the slider — and rides INSIDE the '
      'bar, like every other bar in the app', (tester) async {
    final slot = CutPieceSlot()..hold(_piece(scalePercent: 175));
    await pump(tester, tool: CanvasTool.cutStamp, slot: slot);

    final bar = tester.widget<FieldSlider>(
      find.byKey(const ValueKey<String>('cut-scale-slider')),
    );
    expect(find.text('175%'), findsOneWidget);
    expect(bar.label, AppText.strings.brSize);
    expect(
      bar.divisions,
      400 - CutPiece.minScalePercent,
      reason: 'a per cent is whole — the track stops on one',
    );
  });

  testWidgets('paste and register are disabled without a host handler', (
    tester,
  ) async {
    // A host with no cel behind it shows the buttons dead rather than
    // hiding them, so the panel does not change shape under the hand.
    final slot = CutPieceSlot()..hold(_piece());
    await pump(tester, tool: CanvasTool.cutStamp, slot: slot);
    expect(
      tester
          .toolSettingAction(
            find.byKey(const ValueKey<String>('cut-paste-at-origin-button')),
          )
          .onPressed,
      isNull,
    );

    var pasted = 0;
    await pump(
      tester,
      tool: CanvasTool.cutStamp,
      slot: slot,
      onPasteAtOrigin: () => pasted += 1,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('cut-paste-at-origin-button')),
    );
    expect(pasted, 1);
  });

  // TS4: 유저 — "커서에 달린 프리뷰, 너무 퀄리티가 심함. 해상도가 심각하게
  // 낮음. … 툴설정 프리뷰든 커서 프리뷰든 퀄리티 낮추지마. 원본그대로."
  //
  // The previews used to draw a 20-cell mosaic of alpha-weighted averages,
  // so a one-pixel detail came out as a quarter-strength 2×2 block. The
  // oracle is therefore a LONE pixel: averaging cannot reproduce it.
  group('the held piece previews at its own resolution', () {
    // 40 px so the retired mosaic's 20 cells would be 2×2 blocks — small
    // enough and the grid oversamples, which would let the old code pass.
    const side = 40;

    CutPiece pieceWithDot({
      bool flipHorizontal = false,
      bool flipVertical = false,
    }) {
      final rgba = Uint8List(side * side * 4);
      const dotX = 37;
      const dotY = 3;
      const offset = (dotY * side + dotX) * 4;
      rgba[offset] = 255;
      rgba[offset + 3] = 255;
      return CutPiece(
        image: BrushStampImage(
          id: 'dot',
          width: side,
          height: side,
          rgba: rgba,
        ),
        originLeft: 0,
        originTop: 0,
        flipHorizontal: flipHorizontal,
        flipVertical: flipVertical,
      );
    }

    /// The preview's own pixels, painted at 1:1.
    ///
    /// ⚠️`runAsync`: the image upload lands on the engine, and inside the
    /// fake-async zone its callback never fires — which is a HANG, not a
    /// failure, so this wrapper is not optional.
    Future<Uint8List> render(
      WidgetTester tester,
      CutPiece piece, {
      bool decoded = true,
    }) async {
      final bytes = await tester.runAsync(() async {
        ui.Image? image;
        if (decoded) {
          image = await decodeStraightRgbaImageOnAWorker(
            rgba: piece.image.rgba,
            width: piece.image.width,
            height: piece.image.height,
          );
        }
        final recorder = ui.PictureRecorder();
        final size = Size(side.toDouble(), side.toDouble());
        final canvas = Canvas(recorder, Offset.zero & size);
        paintCutPiece(canvas, Offset.zero & size, piece, image);
        final rendered = await recorder.endRecording().toImage(side, side);
        final data = await rendered.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        rendered.dispose();
        image?.dispose();
        return data!.buffer.asUint8List();
      });
      return bytes!;
    }

    List<int> at(Uint8List pixels, int x, int y) {
      final offset = (y * side + x) * 4;
      return pixels.sublist(offset, offset + 4);
    }

    // ↩️🐛유저 F-69 — 'the blend it is handed is the blend it draws with'
    // was pinned here: the cursor ghost drew the piece in the stamp's own
    // composite through `paintCutPiece`, and this proved the draw used it
    // (the wiring pin, `cut_tool_drag_test`, proves the composite reaches
    // the ghost). brush-fidelity-Q9 (유저 2026-10-18 「통일하면 좋음」) moved
    // the stamp ghost to the overlay's CPU pre-blended tiles; this preview
    // draws only what is HELD.

    testWidgets('a single source pixel lands as a single opaque pixel', (
      tester,
    ) async {
      final pixels = await render(tester, pieceWithDot());
      expect(at(pixels, 37, 3), [255, 0, 0, 255]);
      // Its neighbours stay empty: nothing was averaged into them, which is
      // the whole difference from the mosaic.
      expect(at(pixels, 36, 3), [0, 0, 0, 0]);
      expect(at(pixels, 37, 4), [0, 0, 0, 0]);
    });

    testWidgets('the flips are honoured without re-ordering any bytes', (
      tester,
    ) async {
      // Flipping is a canvas mirror here, not a second copy of the pixels:
      // the decoded image is the piece as cut, and it survives every knob.
      final pixels = await render(
        tester,
        pieceWithDot(flipHorizontal: true, flipVertical: true),
      );
      expect(at(pixels, side - 1 - 37, side - 1 - 3), [255, 0, 0, 255]);
      expect(at(pixels, 37, 3), [0, 0, 0, 0]);
    });

    testWidgets('nothing is drawn before the decode lands', (tester) async {
      // The app's standing answer for "no image yet" is silence, never a
      // degraded stand-in (the surface painter's fallback ladder ends the
      // same way). The window is one frame: the decode starts with the
      // piece, not with the look.
      final pixels = await render(tester, pieceWithDot(), decoded: false);
      expect(pixels.every((byte) => byte == 0), isTrue);
    });

    testWidgets('the widget hands its painter the decoded image', (
      tester,
    ) async {
      final seen = <bool>[];
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 80,
            height: 80,
            child: CutPieceImageHost(
              piece: pieceWithDot(),
              builder: (context, image) {
                seen.add(image != null);
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      );
      expect(seen.first, isFalse, reason: 'the first frame has no image yet');
      // Let the real upload complete, then take the frame it asked for. The
      // wait is for the engine's sake, not the widget's: the upload was
      // started from inside the fake-async zone, so how many real turns its
      // callback needs is not something this test should pretend to know.
      await settleAsync(tester, () => seen.last);
      expect(seen.last, isTrue, reason: 'and the decode arrives right after');
    });

    testWidgets('🚨the screen standing again in a context made anew decodes '
        'the piece again, nothing in it moved', (tester) async {
      addTearDown(LostScreen.debugForget);
      final images = <ui.Image?>[];
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 80,
            height: 80,
            child: CutPieceImageHost(
              piece: pieceWithDot(),
              builder: (context, image) {
                images.add(image);
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      );
      await settleAsync(tester, () => images.last != null);
      final first = images.last!;

      LostScreen.debugStandAgain((
        reason: 0x300E,
        seenAt: DateTime(2026, 11, 26, 9, 15),
        by: ScreenGoneBy.engine,
      ));
      await settleAsync(tester, () => images.last != first);

      expect(images.last, isNotNull, reason: 'decoded in the new context');
      expect(first.debugDisposed, isTrue, reason: 'the old let go once landed');
    });
  });
}
