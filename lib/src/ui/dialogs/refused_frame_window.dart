import 'package:flutter/material.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;

import '../text/app_strings.dart';
import '../widgets/app_window.dart';
import 'unread_cel_window.dart';

/// Why the graphics device would not draw a frame, in a sentence: it asks
/// for more than the device takes at once — which no try again changes, and
/// a value does — or the device did not do it.
///
/// 🚨NEVER THE ENGINE'S OWN WORDS (「Bad state: … a page holds 32767」): the
/// loss log keeps those (`EngineRefusals`).
String refusedFrameWhyWords(GpuRefused why) => why.ofMoreThanAPage
    ? AppText.strings.gpuTooLargeNotice
    : AppText.strings.refusedFrameWhy;

/// The window of a frame the graphics device refused, its device standing —
/// the one a picture that would not read has ([askOfAPicture]), and by the
/// same rule: what the app could not do is said, and the person chooses
/// ([ways]). [what] names the frames, where the window is not over the one
/// it is of.
Future<void> askOfARefusedFrame(
  BuildContext context, {
  required GpuRefused why,
  List<String> what = const [],
  required List<UnreadCelWay> ways,
}) => askOfAPicture(context, (
  title: AppText.strings.refusedFrameTitle,
  why: refusedFrameWhyWords(why),
  heading: AppText.strings.refusedFrameHeading,
  what: what,
), ways);

/// The ways out of the canvas's window of a refused frame: closed, and
/// [drawAgain].
List<UnreadCelWay> waysOfARefusedFrame({required void Function() drawAgain}) => [
  UnreadCelWay(
    label: AppText.strings.commonClose,
    key: const ValueKey<String>('refused-frame-close'),
    tooltip: '',
    press: () async => true,
    walksAway: true,
  ),
  _drawAgain(AppText.strings.refusedFrameDrawAgainTip, drawAgain),
];

/// The ways out of an export that met a frame the graphics device refused:
/// [leaveOut], the export going on without it, and [drawAgain] — as past a
/// picture that would not read ([waysToExportPastAnUnreadCel]).
List<UnreadCelWay> waysToExportPastARefusedFrame({
  required void Function() drawAgain,
  required void Function() leaveOut,
}) => [
  UnreadCelWay(
    label: AppText.strings.unreadCelLeaveOut,
    key: const ValueKey<String>('refused-frame-leave-out'),
    tooltip: AppText.strings.refusedFrameLeaveOutTip,
    press: () async {
      leaveOut();
      return true;
    },
  ),
  _drawAgain(AppText.strings.refusedFrameDrawAgainToExport, drawAgain),
];

UnreadCelWay _drawAgain(String tooltip, void Function() drawAgain) =>
    UnreadCelWay(
      label: AppText.strings.refusedFrameDrawAgain,
      key: const ValueKey<String>('refused-frame-draw-again'),
      tooltip: tooltip,
      emphasis: AppWindowActionEmphasis.primary,
      press: () async {
        drawAgain();
        return true;
      },
    );
