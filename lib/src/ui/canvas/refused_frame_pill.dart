import 'dart:async';

import 'package:flutter/material.dart';

import '../dialogs/refused_frame_window.dart';
import '../playback/frame_wait_mark.dart';
import '../text/app_strings.dart';
import 'canvas_warning_pill.dart';

/// The warning the canvas wears while the graphics device refuses the frame
/// it stands on ([FramesWaiting.refused]) — as long as it does: the notice
/// of a refusal is put up once a cause, a run (`EngineRefusals`), and the
/// canvas stood on another picture after it, or on none, with no word.
///
/// 🚨card a-tall-wave-warp-is-refused-by-the-engine-and-blanks-the-canvas
/// (1.0.2): 「알림이 한 번 뜬 뒤로는 앱이 말없이 앞 그림에 멈춘다」.
///
/// Beside the pill of pictures that would not read (`UnreadCelsPill`), in
/// the place the canvas gives its warnings (`BrushCanvasPanel.warning`).
class RefusedFramePill extends StatelessWidget {
  const RefusedFramePill({super.key});

  @override
  Widget build(BuildContext context) {
    final place = FrameWaitPlace.of(context);
    if (place == null) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder(
      valueListenable: place.refused,
      builder: (context, refused, _) => refused.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: 4),
              child: RefusedFrameWarning(refused),
            ),
    );
  }
}

/// 「그리지 못한 프레임」 on the canvas's warning pill ([CanvasWarningPill]);
/// pressed, the window says why, and asks for [frames] again where the
/// person has it asked.
///
/// ONE for the canvas ([RefusedFramePill]) and the export window's preview
/// (`ExportPreviewPanel`), as the warning of an unread picture is.
class RefusedFrameWarning extends StatelessWidget {
  const RefusedFrameWarning(this.frames, {super.key});

  /// The frames refused: one, or a frame and its ghosts.
  final List<RefusedFrame> frames;

  @override
  Widget build(BuildContext context) => CanvasWarningPill(
    name: 'refused-frame-pill',
    words: AppText.strings.refusedFrameHeading,
    onOpen: () => unawaited(
      askOfARefusedFrame(
        context,
        why: frames.first.why,
        ways: waysOfARefusedFrame(
          drawAgain: () {
            for (final frame in frames) {
              frame.again();
            }
          },
        ),
      ),
    ),
  );
}
