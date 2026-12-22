import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/build_stamp.dart';
import '../../native/device_description.dart';
import '../../services/feedback/feedback_forms.dart';
import '../shortcuts/editor_action_registry.dart';
import '../shortcuts/editor_shortcut_scope.dart';
import '../text/app_strings.dart';
import '../widgets/app_window.dart';
import 'open_page.dart';

/// Opens [FeedbackWindow]; the chosen form opens through [open] — the
/// system browser unless a test hands its own.
Future<void> showFeedbackWindow(
  BuildContext context, {
  PageOpener open = openInBrowser,
  DeviceDescription Function() describe = DeviceDescriptions.read,
}) => showDialog<void>(
  context: context,
  builder: (context) => FeedbackWindow(open: open, describe: describe),
);

/// 🗣️I-139-Q2 (유저 2026-10-28): 「의견 보내기」 is ONE row, and this window
/// chooses between the two forms — text alone, or with screenshots and
/// videos behind Google's sign-in. Either opens with the device and the
/// build already answered ([FeedbackForm.prefilled]).
class FeedbackWindow extends StatelessWidget {
  const FeedbackWindow({super.key, required this.open, required this.describe});

  final PageOpener open;
  final DeviceDescription Function() describe;

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    void choose(FeedbackForm form) {
      // What stays when this window goes, for the notice a page that does
      // not open is told in.
      final under = Navigator.of(context).context;
      Navigator.of(context).pop();
      unawaited(
        openPage(under, form.prefilled(describe(), buildStamp), open: open),
      );
    }

    return AppWindow(
      windowKey: const ValueKey<String>('feedback-window'),
      title: editorActionLabel(EditorActionIds.sendFeedback),
      titleIcon: Icons.feedback_outlined,
      onClose: () => Navigator.of(context).pop(),
      width: 420,
      body: const SizedBox.shrink(),
      bodyPadding: EdgeInsets.zero,
      actions: [
        AppWindowAction(
          label: strings.feedbackTextOnly,
          actionKey: const ValueKey<String>('feedback-text-only'),
          onPressed: () => choose(FeedbackForm.text),
        ),
        AppWindowAction(
          label: strings.feedbackWithFiles,
          actionKey: const ValueKey<String>('feedback-with-files'),
          onPressed: () => choose(FeedbackForm.files),
        ),
      ],
    );
  }
}
