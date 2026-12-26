import 'dart:io';
import 'dart:ui' as ui show PlatformMessageResponseCallback;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/ui_scale.dart';
import 'package:anicel/src/ui/ui_scaled_outbound.dart';

import '../helpers/chrome_drawn_at.dart';
import '../helpers/scaled_test_binding.dart';

/// Card the-sheet-memo-field-shows-no-ime-candidate-window (유저 12-12):
/// the IME's windows opened down and right of the letters in every field —
/// the app at a UI scale below 100% told the IME a place 1/scale as far from
/// the window's corner ([UiScaledOutbound]).
void main() {
  ScaledTestBinding.ensureInitialized();

  tearDown(() => AppUiScale.stop.value = AppUiScale.defaultStop);

  const codec = JSONMethodCodec();
  const place = 'TextInput.setEditableSizeAndTransform';

  /// Where an embedder puts the corner of the field [said] stands at, in
  /// physical pixels of a window of [raw] — as Windows' does
  /// (`TextInputPlugin::GetCursorRect`, then the window's own ratio).
  Offset cornerAt(ByteData said, double raw) {
    final call = codec.decodeMethodCall(said);
    final transform = [
      for (final value in (call.arguments as Map)['transform'] as List)
        (value as num).toDouble(),
    ];
    return Offset(transform[12], transform[13]) * raw;
  }

  ByteData placeCall(List<double> transform) => codec.encodeMethodCall(
    MethodCall(place, {'width': 200.0, 'height': 20.0, 'transform': transform}),
  );

  testWidgets('🚨what is told the platform by hand stands where it is shown '
      'too: the button the iPad hangs its share window on', (tester) async {
    tester.view.physicalSize = const Size(2000, 1200);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    drawChromeAt(0.8);
    const button = ValueKey<String>('button');
    await tester.pumpWidget(
      const MaterialApp(
        home: Stack(
          children: [
            Positioned(
              left: 500,
              top: 300,
              width: 100,
              height: 20,
              child: SizedBox(key: button),
            ),
          ],
        ),
      ),
    );

    final shown = tester.binding.renderViews.single.configuration
        .toMatrix()
        .getMaxScaleOnAxis();
    final place = placeOnThePlatform(tester.element(find.byKey(button)));
    expect(
      Rect.fromLTRB(
        place.left * 2,
        place.top * 2,
        place.right * 2,
        place.bottom * 2,
      ),
      rectMoreOrLessEquals(
        Rect.fromLTWH(500 * shown, 300 * shown, 100 * shown, 20 * shown),
        epsilon: 0.01,
      ),
      reason: 'the embedder lays its own pixels of 2 to one',
    );
    expect(shown, isNot(2.0), reason: 'premise: the chrome is scaled');
  });

  testWidgets('🚨drawn at 80% the IME is told the field stands where it is '
      'shown', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    drawChromeAt(0.8);
    await tester.pumpWidget(
      const MaterialApp(
        home: Material(
          child: Stack(
            children: [
              Positioned(
                left: 600,
                top: 400,
                width: 200,
                child: TextField(),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.showKeyboard(find.byType(TextField));
    await tester.pumpAndSettle();
    final sent = tester.testTextInput.log.lastWhere(
      (call) => call.method == place,
    );
    final said = codec.encodeMethodCall(sent);
    final shown =
        tester.getTopLeft(find.byType(EditableText)) *
        tester.view.devicePixelRatio *
        0.8;

    expect(cornerAt(UiScaledOutbound.placed(said)!, 1.0), shown);
    // ⛔What the framework says by itself, in the app's own units: 1/0.8
    // as far from the corner — the IME's windows down and right of the
    // letters.
    expect(cornerAt(said, 1.0), shown / 0.8);
  });

  test('a place goes out scaled; nothing else is touched', () async {
    final heard = <(String, ByteData?)>[];
    final out = UiScaledOutbound(_Heard(heard));
    final said = placeCall([
      1, 0, 0, 0, //
      0, 1, 0, 0, //
      0, 0, 1, 0, //
      600, 400, 0, 1,
    ]);
    final state = codec.encodeMethodCall(
      const MethodCall('TextInput.setEditingState', {'text': 'かんじ'}),
    );

    drawChromeAt(0.8);
    await out.send('flutter/textinput', said);
    await out.send('flutter/textinput', state);
    await out.send('anicel/keyboard', said);
    drawChromeAt(1);
    await out.send('flutter/textinput', said);

    expect(cornerAt(heard[0].$2!, 1.0), const Offset(480, 320));
    expect(heard[1].$2, same(state));
    expect(heard[2].$2, same(said));
    expect(heard[3].$2, same(said));
  });

  test('the app binding sends through it', () {
    final source = File('lib/src/ui/ui_scale_binding.dart').readAsStringSync();
    expect(source, contains('UiScaledOutbound(super.createBinaryMessenger())'));
  });
}

class _Heard implements BinaryMessenger {
  _Heard(this.heard);

  final List<(String, ByteData?)> heard;

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    heard.add((channel, message));
    return null;
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {}

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) => throw UnimplementedError();
}
