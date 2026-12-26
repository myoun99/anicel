import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuCompositeVariant;
import 'package:anicel/main.dart';
import 'package:anicel/src/models/app_gpu_settings.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/pen_trials.dart';
import 'package:anicel/src/ui/debug/input_inspector.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';

import '../../helpers/app_icon_button_probe.dart';

/// The debug window is ONE switch (유저 2026-11-24,
/// one-debug-window-shows-everything Q2): what is worth pinning is that it
/// stays OFF unless asked for — a window left on ships the instruments
/// across the user's canvas —, that the inspector answers to it and no
/// switch of its own, and that Flutter's own graphs, which the window's
/// graph replaced, are never drawn.
void main() {
  tearDown(MeasurementMode.reset);

  test('off unless --dart-define=QA_DEBUG_WINDOW=true seeds it, and back '
      'to that after a reset', () {
    expect(
      MeasurementMode.startWithDebugWindow,
      isFalse,
      reason: 'default builds must not draw the debug window',
    );
    expect(
      MeasurementMode.debugWindow.value,
      MeasurementMode.startWithDebugWindow,
    );
    MeasurementMode.debugWindow.value = true;
    MeasurementMode.reset();
    expect(
      MeasurementMode.debugWindow.value,
      MeasurementMode.startWithDebugWindow,
    );
  });

  // The composite's window is off in every build till the debug window's
  // head throws it (유저 2026-11-25 Q15 「기본은 끔」), and a reset takes it
  // back off — a test that threw it leaves no other one windowed.
  testWidgets("the composite's window is off till the debug window's head "
      'throws it, and off again after a reset', (tester) async {
    expect(MeasurementMode.tentWindow.value, isFalse);
    MeasurementMode.debugWindow.value = true;
    await tester.pumpWidget(const AnicelApp());
    await tester.pump();
    final button = find.byKey(
      const ValueKey<String>('debug-window-tent-window'),
    );
    await tester.tap(button);
    await tester.pump();
    expect(MeasurementMode.tentWindow.value, isTrue);
    await tester.tap(button);
    await tester.pump();
    expect(MeasurementMode.tentWindow.value, isFalse);
    MeasurementMode.tentWindow.value = true;
    MeasurementMode.reset();
    expect(MeasurementMode.tentWindow.value, isFalse);
  });

  // 유저 2026-12-25 (F-749): the bend is chosen by drawing with it and
  // without — off till thrown, and off again after a reset.
  testWidgets('a quick stroke is bent only once the head throws it', (
    tester,
  ) async {
    expect(MeasurementMode.bentStrokes.value, isFalse);
    MeasurementMode.debugWindow.value = true;
    await tester.pumpWidget(const AnicelApp());
    await tester.pump();
    final button = find.byKey(
      const ValueKey<String>('debug-window-bent-strokes'),
    );
    await tester.tap(button);
    await tester.pump();
    expect(MeasurementMode.bentStrokes.value, isTrue);
    await tester.tap(button);
    await tester.pump();
    expect(MeasurementMode.bentStrokes.value, isFalse);
    MeasurementMode.bentStrokes.value = true;
    MeasurementMode.reset();
    expect(MeasurementMode.bentStrokes.value, isFalse);
  });

  // On from the start since 1.0.2, for who meets a trouble of it to turn off
  // — through the app's settings, which keep it between runs, beside whatever
  // else they hold.
  testWidgets('whether strokes are seen beneath the window is the debug '
      "window's head's to throw, and the app's settings' to keep", (
    tester,
  ) async {
    addTearDown(AppGpu.debugReset);
    MeasurementMode.debugWindow.value = true;
    await tester.pumpWidget(const AnicelApp());
    await tester.pump();
    AppGpu.settings.value = const AppGpuSettings(
      pluginShare: FxPluginShare.tenMillion,
      beneathTheWindow: true,
    );
    await tester.pump();
    final button = find.byKey(
      const ValueKey<String>('debug-window-beneath-the-window'),
    );
    await tester.tap(button);
    await tester.pump();
    expect(
      AppGpu.settings.value,
      const AppGpuSettings(
        pluginShare: FxPluginShare.tenMillion,
        beneathTheWindow: false,
      ),
    );
    await tester.tap(button);
    await tester.pump();
    expect(AppGpu.settings.value.beneathTheWindow, isTrue);
  });

  // Cards a-real-pens-line-trails-more-than-a-mouses and
  // the-brush-cursor-stands-at-a-strokes-first-point: in the builds made on
  // this machine, and where drivers say a pen late and Windows holds its
  // cursor. Card every-platforms-pen-is-read-as-near-to-the-tablet-as-it-
  // lets-us: where Android holds a pen over the glass, and where iPadOS may
  // hand a Pencil's points over and show a picture sooner.
  testWidgets('what is tried of the pen, each where it is to be had, is the '
      "debug window's head's to throw, kept with the input's settings", (
    tester,
  ) async {
    addTearDown(
      () => AppInput.settings.value = AppInputSettings.testCorpusBaseline,
    );
    MeasurementMode.debugWindow.value = true;
    await tester.pumpWidget(const AnicelApp());
    await tester.pump();
    Finder button(PenTrial trial) => find.byKey(
      ValueKey<String>('debug-window-pen-trial-${trial.name}'),
    );
    final had = [
      for (final trial in PenTrial.values)
        if (button(trial).evaluate().isNotEmpty) trial,
    ];
    expect(had, switch (defaultTargetPlatform) {
      TargetPlatform.windows => [PenTrial.byItsReports, PenTrial.cursorAlong],
      TargetPlatform.android => [PenTrial.hoverAtOnce],
      TargetPlatform.iOS => [
        PenTrial.pencilWithinTheFrame,
        PenTrial.pictureSooner,
      ],
      _ => <PenTrial>[],
    });
    final settings = AppInput.settings;
    final off = settings.value;
    expect(off.penTrials, const PenTrials());
    // Each thrown by its own, on and then off.
    final thrown = <PenTrial>{};
    for (final (press, on) in [
      for (final trial in had) (trial, true),
      for (final trial in had) (trial, false),
    ]) {
      await tester.tap(button(press));
      await tester.pump();
      on ? thrown.add(press) : thrown.remove(press);
      expect(
        settings.value,
        off.copyWith(penTrials: PenTrials({...thrown})),
        reason: '$press',
      );
      expect(
        tester.appIconButton(button(press)).isSelected,
        on,
        reason: '$press',
      );
    }
  }, variant: const TargetPlatformVariant({
    TargetPlatform.windows,
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.macOS,
  }));

  // The composite's variant is none in every build till the debug window's
  // head throws it (유저 2026-11-26 Q1 「기본은 끔」): each press the next,
  // in the engine's order, back to none — and a reset takes it back to
  // none, so a test that threw it leaves no other one's pictures wrong.
  testWidgets("the composite's variant is none till the debug window's head "
      'throws it, each press the next, and none after a reset', (
    tester,
  ) async {
    expect(MeasurementMode.compositeVariant.value, GpuCompositeVariant.none);
    MeasurementMode.debugWindow.value = true;
    await tester.pumpWidget(const AnicelApp());
    await tester.pump();
    final button = find.byKey(
      const ValueKey<String>('debug-window-composite-variant'),
    );
    final pressed = <GpuCompositeVariant>[];
    for (var press = 0; press < GpuCompositeVariant.values.length; press++) {
      await tester.tap(button);
      await tester.pump();
      pressed.add(MeasurementMode.compositeVariant.value);
    }
    expect(pressed, [
      GpuCompositeVariant.noBlend,
      GpuCompositeVariant.oneRow,
      GpuCompositeVariant.noRead,
      GpuCompositeVariant.storedWord,
      GpuCompositeVariant.normalOnly,
      GpuCompositeVariant.floatDivision,
      GpuCompositeVariant.none,
    ]);
    MeasurementMode.compositeVariant.value = GpuCompositeVariant.noRead;
    MeasurementMode.reset();
    expect(MeasurementMode.compositeVariant.value, GpuCompositeVariant.none);
  });

  // The engine numbers the variants as composite.wgsl does
  // (`composite_variant`): a name the shader numbered otherwise would
  // measure another part than the button says.
  test("the variants are numbered as the composite's shader numbers them", () {
    final shader = File(
      'packages/gpu_engine/rust/src/kernels/composite/composite.wgsl',
    ).readAsStringSync();
    for (final variant in GpuCompositeVariant.values.skip(1)) {
      final constant = variant.name
          .replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]}')
          .toUpperCase();
      expect(
        shader,
        contains('const VARIANT_$constant: u32 = ${variant.index}u;'),
      );
    }
  });

  test('the input inspector answers to the one switch', () {
    expect(InputInspector.visible, same(MeasurementMode.debugWindow));
  });

  testWidgets('Flutter\'s frame-timing graphs are never drawn — the '
      'window\'s graph stands in their place', (tester) async {
    MeasurementMode.debugWindow.value = true;
    await tester.pumpWidget(const AnicelApp());
    await tester.pump();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp))
          .showPerformanceOverlay,
      isFalse,
    );
  });
}
