import 'dart:async';

import 'package:flutter/material.dart';

import '../text/app_strings.dart';
import '../widgets/app_window.dart';
import 'app_confirm_dialog.dart';
import 'dialog_verb.dart';

/// One way out of the window a cel whose picture would not read opens
/// ([askOfAnUnreadCel]).
class UnreadCelWay {
  const UnreadCelWay({
    required this.label,
    required this.key,
    required this.tooltip,
    required this.press,
    this.emphasis = AppWindowActionEmphasis.quiet,
  });

  final String label;
  final ValueKey<String> key;

  /// What pressing it leaves behind: what is lost, and whether Undo brings
  /// it back — 🗣️an-edit-can-start-from-an-empty-cel-when-its-room-file-
  /// misses-a-read-Q2 (유저 12-16: 「그런건 중요하니까 툴팁으로 표시하게하고」).
  final String tooltip;

  /// The press, answering whether the window goes: a read that read nothing
  /// leaves it standing over the same picture. Null greys the button in
  /// its place — a way this picture has not got is still where it is.
  final Future<bool> Function()? press;

  final AppWindowActionEmphasis emphasis;
}

/// 🚨THE window a cel whose picture would not read opens — an edit's and
/// an export's alike: WHAT would not read ([what], its places as every
/// notice names a cel), WHY ([why]) and the ways out ([ways]), left to
/// right.
///
/// 🗣️유저 12-16 (an-export-goes-out-without-a-cel-it-could-not-read-a-moment
/// -Q1): 「투명하게 공개하고 선택지 주는게 중요 … 해당 상황 메시지로 알리고
/// … 뭘 못읽었는지는 메시지창에서 표시」 — the app solved nothing here (it
/// read again already), so it says what it could not do and lets the
/// person choose.
///
/// [staysUntilAnswered]: an export's window, whose walking away would
/// answer nothing it asked ([showDialogVerb]).
Future<void> askOfAnUnreadCel(
  BuildContext context, {
  required List<String> what,
  required String why,
  required List<UnreadCelWay> ways,
  bool staysUntilAnswered = false,
}) => showDialogVerb<bool>(
  context,
  (context) => _UnreadCelWindow(what: what, why: why, ways: ways),
  staysUntilAnswered: staysUntilAnswered,
);

/// The ways out of an edit of a picture that would not read — 🗣️-Q2 (유저
/// 12-16: 「버튼4개. 다시읽기, 대상 그림 마지막 기록 불러오기, 대상 그림
/// 초기화, 취소」): [readAgain], [takeLastSaved] — null where the project
/// file keeps no saved picture of it — [startBlank], and a cancel that
/// changes nothing. ⚠️「대상 그림」 is the window's sentence's, so the
/// buttons do not say it (맡김).
List<UnreadCelWay> waysToDrawOnAnUnreadCel({
  required Future<bool> Function() readAgain,
  required Future<void> Function()? takeLastSaved,
  required void Function() startBlank,
}) {
  final strings = AppText.strings;
  return [
    UnreadCelWay(
      label: strings.commonCancel,
      key: const ValueKey<String>('unread-cel-cancel'),
      tooltip: strings.unreadCelCancelTip,
      press: () async => true,
    ),
    // ⛔Danger, as every answer that throws work away wears it
    // (`ConfirmChoice.emphasis`): the picture that did not read goes.
    UnreadCelWay(
      label: strings.unreadCelReset,
      key: const ValueKey<String>('unread-cel-reset'),
      tooltip: strings.unreadCelResetTip,
      emphasis: AppWindowActionEmphasis.danger,
      press: () async {
        startBlank();
        return true;
      },
    ),
    // ⛔Danger too: what was done to it since its save goes.
    UnreadCelWay(
      label: strings.unreadCelLastSaved,
      key: const ValueKey<String>('unread-cel-last-saved'),
      tooltip: takeLastSaved == null
          ? strings.unreadCelNoLastSavedTip
          : strings.unreadCelLastSavedTip,
      emphasis: AppWindowActionEmphasis.danger,
      press: switch (takeLastSaved) {
        final take? => () async {
          await take();
          return true;
        },
        null => null,
      },
    ),
    UnreadCelWay(
      label: strings.unreadCelReadAgain,
      key: const ValueKey<String>('unread-cel-read-again'),
      tooltip: strings.unreadCelReadAgainToDraw,
      emphasis: AppWindowActionEmphasis.primary,
      press: readAgain,
    ),
  ];
}

/// The ways out of an export that met a picture that would not read —
/// 🗣️-Q1 (유저 12-16: 「다시 읽기 시도하는 버튼 두고, 뺀 채로 내보내는 버튼
/// 둠」): [readAgain], and [leaveOut], the export going on without it.
List<UnreadCelWay> waysToExportPastAnUnreadCel({
  required Future<bool> Function() readAgain,
  required void Function() leaveOut,
}) {
  final strings = AppText.strings;
  return [
    UnreadCelWay(
      label: strings.unreadCelLeaveOut,
      key: const ValueKey<String>('unread-cel-leave-out'),
      tooltip: strings.unreadCelLeaveOutTip,
      press: () async {
        leaveOut();
        return true;
      },
    ),
    UnreadCelWay(
      label: strings.unreadCelReadAgain,
      key: const ValueKey<String>('unread-cel-read-again'),
      tooltip: strings.unreadCelReadAgainToExport,
      emphasis: AppWindowActionEmphasis.primary,
      press: readAgain,
    ),
  ];
}

class _UnreadCelWindow extends StatefulWidget {
  const _UnreadCelWindow({
    required this.what,
    required this.why,
    required this.ways,
  });

  final List<String> what;
  final String why;
  final List<UnreadCelWay> ways;

  @override
  State<_UnreadCelWindow> createState() => _UnreadCelWindowState();
}

class _UnreadCelWindowState extends State<_UnreadCelWindow> {
  /// A press under way: every way waits for it — one read again at a time,
  /// and no reset while it reads.
  bool _pressing = false;

  Future<void> _press(Future<bool> Function() press) async {
    setState(() => _pressing = true);
    var goes = false;
    try {
      goes = await press();
    } finally {
      if (mounted) {
        if (goes) {
          Navigator.of(context).pop(true);
        } else {
          setState(() => _pressing = false);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => AppConfirmDialog(
    windowKey: const ValueKey<String>('unread-cel-window'),
    title: AppText.strings.unreadCelTitle,
    message: widget.why,
    // The list IS what the window is about (「뭘 못읽었는지는
    // 메시지창에서 표시」), so it starts open (`DetailsDisclosure`).
    details: [
      NoticeDetails(
        widget.what,
        heading: AppText.strings.unreadCelHeading,
        open: true,
      ),
    ],
    actions: [
      for (final way in widget.ways)
        AppWindowAction(
          label: way.label,
          actionKey: way.key,
          emphasis: way.emphasis,
          tooltip: way.tooltip,
          onPressed: switch (way.press) {
            final press? when !_pressing => () => unawaited(_press(press)),
            _ => null,
          },
        ),
    ],
  );
}
