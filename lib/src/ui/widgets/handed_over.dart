import 'package:flutter/widgets.dart';

/// The value a control last handed its host, for as long as the control
/// still shows the one before — what the next press on it counts from.
///
/// 🗣️F-748 (유저 2026-12-23): 「연타하면 제대로 바로바로 반응안하고
/// 씹히거나 느리게 반응할때가있음 … 버튼 연타시 발생하는거같은데 다양하게
/// 확인」. A control counting a step from the value it was BUILT with lands
/// two presses inside one frame on the same number, and one of them is lost
/// (🔬 ten presses of a bar's + 80 ms apart moved the brush's size two
/// steps, on a machine whose frames came slower than that — 검증/서피스
/// 12-24).
///
/// For a control that hands its host a VALUE. One that hands over a MOVE
/// cannot count for its host: it hands its moves on once a frame, each to a
/// host built with the last (`DragValueLabel.onDragDelta`).
class HandedOver<T extends Object> {
  T? _value;

  /// Where a press counts from: what was handed over since the last frame,
  /// else what the control was [built] with.
  T orBuilt(T built) => _value ?? built;

  /// The control hands [value] over. It stands until the next frame is
  /// built: by then the control is built with it — or with what its host
  /// made of it, and that is what it counts from again.
  void note(T value) {
    if (_value == null) {
      WidgetsBinding.instance
        ..addPostFrameCallback((_) => _value = null)
        ..ensureVisualUpdate();
    }
    _value = value;
  }
}
