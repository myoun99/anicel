// An exit the app grants tells the engine the app goes before the app does
// (HomePage._handleExitRequested): macOS and Linux shut the engine down
// with no plugin told, and a kernel the engine still compiled would tell
// the gone isolate, which ends the process (card
// a-closing-app-waits-out-the-kernels-it-compiles-ahead). What the engine
// had on its way as the exit was granted is told to no one.
import 'dart:ffi' show Bool, NativeCallable, Uint64, Void;
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

void main() {
  testWidgets('what the engine had on its way as the exit was granted is '
      'told to no one', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    final heard = <int>[];
    final listener = NativeCallable<Void Function(Uint64, Bool)>.listener(
      (int number, bool _) => heard.add(number),
    );
    addTearDown(listener.close);
    Future<void> waited(int millis) => tester.runAsync(
      () => Future<void>.delayed(Duration(milliseconds: millis)),
    );

    expect(
      GpuEngine.debugToldAfter(listener.nativeFunction, 5, millis: 0),
      isTrue,
    );
    await waited(400);
    expect(heard, [5], reason: 'LIVENESS — the engine tells this listener');

    expect(
      GpuEngine.debugToldAfter(listener.nativeFunction, 7, millis: 1000),
      isTrue,
    );
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
    await waited(1500);
    expect(heard, [5]);
  });
}
