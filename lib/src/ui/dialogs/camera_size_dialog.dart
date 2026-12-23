import 'package:flutter/material.dart';

import '../../models/canvas_size.dart';
import '../text/app_strings.dart';
import 'canvas_size_dialog.dart' show CanvasSizeDialog, SizeWindow;
import 'size_fields_row.dart';

/// The project camera (shooting frame) size — W×H fields plus the common
/// production frames. Pops the entered [CanvasSize], or nothing on cancel.
///
/// No anchor grid: the camera is a lens spec, not pixels — poses stay put
/// and every cut re-frames through `CameraPose.scale` against the new
/// width. Bounds reuse [CanvasSizeDialog]'s typing limits: both fields
/// answer "how big may a document dimension be typed", which is the one
/// of the app's two ceilings that is actually a limit.
///
/// [onAdjustOnCanvas] opens the camera's frame on the canvas instead
/// (I-80): the window closes, and the size is dragged where the frame
/// stands.
Future<CanvasSize?> showCameraSizeDialog(
  BuildContext context, {
  required CanvasSize initialSize,
  VoidCallback? onAdjustOnCanvas,
}) {
  return showDialog<CanvasSize>(
    context: context,
    builder: (context) => _CameraSizeDialog(
      initialSize: initialSize,
      onAdjustOnCanvas: onAdjustOnCanvas,
    ),
  );
}

class _CameraSizeDialog extends StatelessWidget {
  const _CameraSizeDialog({required this.initialSize, this.onAdjustOnCanvas});

  final CanvasSize initialSize;
  final VoidCallback? onAdjustOnCanvas;

  /// The common production frames: a quarter of FHD (qHD), then the
  /// screens' sizes ([videoSizePresets]).
  ///
  /// 🗣️I-80 (유저 2026-10-06): 「카메라 크기 창도 버튼들 이제
  /// 리스트팝오버로서 여러 프리셋 준비해서 거기서 선택하는방식으로. 선택하면
  /// 적용되서 숫자 바뀌는느낌」 — the list the canvas size window offers.
  /// ↩️They were three chips (960 × 540, HD, FHD).
  static const _presets = <SizePreset>[
    (name: 'qHD', size: CanvasSize(width: 960, height: 540)),
    ...videoSizePresets,
  ];

  @override
  Widget build(BuildContext context) => SizeWindow(
    keyPrefix: 'camera-size',
    windowKey: const ValueKey<String>('camera-size-dialog'),
    actionKeys: (
      cancel: const ValueKey<String>('camera-size-cancel-button'),
      submit: const ValueKey<String>('camera-size-apply-button'),
    ),
    title: AppText.strings.cameraSizeTitle,
    titleIcon: Icons.videocam_outlined,
    initialSize: initialSize,
    presets: const [_presets],
    onAdjustOnCanvas: onAdjustOnCanvas,
    submitLabel: AppText.strings.commonApply,
    onSubmit: (size) => Navigator.of(context).pop(size),
  );
}
