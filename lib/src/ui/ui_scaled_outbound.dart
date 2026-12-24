import 'dart:ui' as ui show PlatformMessageResponseCallback;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart'
    show BuildContext, MatrixUtils, Offset, Rect, RenderBox;

import '../models/app_ui_scale.dart';

/// 🚨★★★THE FOURTH HALF OF THE UI SCALE: WHERE THE APP TELLS THE PLATFORM
/// A PLACE. Card the-sheet-memo-field-shows-no-ime-candidate-window — 유저
/// 12-12: 「예측후보창이 텍스트랑 다른곳에 뜨는게 근본적인 원인인가?」.
///
/// The app lays out in `raw × uiScale` (`UiScaleViewConfiguration`), and
/// every embedder reads the places the framework sends it in `raw` alone.
/// A text field tells the IME where it stands by the transform from its
/// box to the root (`TextInput.setEditableSizeAndTransform`), which stops
/// below the root's own scale. So at any scale but 100% the IME was told
/// the letters stood 1/scale as far from the window's corner as they do.
/// Its windows opened down and right of them, and none at all past the
/// window's right edge (실기 12-12): the text tool +220, +150 px; the
/// timesheet on the floor +200, +70; the conte paper on the right rail, no
/// window.
///
/// Fixed HERE, on the way out, for every field at once — as the pointer is
/// fixed at the packet on the way in. The transform is scaled ahead of
/// everything else, into the units the embedder reads. The rects sent
/// beside it (the caret's, the composing text's) are the field's own and
/// go through this transform, so they need nothing.
///
/// ⚠️`flutter_test` cannot wear this: its binding casts the messenger to
/// its own. [placed] is the rule, and the binding's wiring is read from
/// its source.
class UiScaledOutbound implements BinaryMessenger {
  UiScaledOutbound(this._inner);

  final BinaryMessenger _inner;

  static const String _textInput = 'flutter/textinput';
  static const String _placeMethod = 'TextInput.setEditableSizeAndTransform';
  static const JSONMethodCodec _codec = JSONMethodCodec();

  /// [message] for the text input channel, the place it says in the
  /// embedder's units at [scale] — what the chrome is drawn at
  /// ([AppUiScale.drawn]) where none is given.
  /// Any other message is handed back as it is.
  static ByteData? placed(ByteData? message, {double? scale}) {
    final by = scale ?? AppUiScale.drawn;
    if (message == null || by == 1.0 || !by.isFinite || by <= 0) {
      return message;
    }
    final call = _codec.decodeMethodCall(message);
    if (call.method != _placeMethod) {
      return message;
    }
    final said = call.arguments as Map<String, Object?>;
    final transform = Matrix4.fromList([
      for (final value in said['transform']! as List<Object?>)
        (value! as num).toDouble(),
    ]);
    return _codec.encodeMethodCall(
      MethodCall(_placeMethod, {
        ...said,
        'transform': (Matrix4.diagonal3Values(by, by, 1)..multiply(transform))
            .storage
            .toList(),
      }),
    );
  }

  @override
  Future<ByteData?>? send(String channel, ByteData? message) => _inner.send(
    channel,
    channel == _textInput ? placed(message) : message,
  );

  @override
  void setMessageHandler(String channel, MessageHandler? handler) =>
      _inner.setMessageHandler(channel, handler);

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) =>
      // ignore: deprecated_member_use
      _inner.handlePlatformMessage(channel, data, callback);
}

/// Where [context]'s box stands in the embedder's own units — for a call
/// that tells the platform a place itself, as the share window is hung on
/// the button it was pressed at (`ShareSheet`).
Rect placeOnThePlatform(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  final by = AppUiScale.drawn;
  return MatrixUtils.transformRect(
    Matrix4.diagonal3Values(by, by, 1)..multiply(box.getTransformTo(null)),
    Offset.zero & box.size,
  );
}
