import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/bitmap_surface.dart';
import '../../models/brush_frame_key.dart';
import '../../native/lost_screen.dart';
import '../../services/brush_frame_editing_coordinator.dart';
import '../../services/brush_frame_store.dart'
    show CelKeptIn, CelReadMiss, CelUnreadableNow, LastSavedCel;
import '../../services/cache_invalidation_executor.dart'
    show CacheInvalidationSink;
import '../../services/history_manager.dart';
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
    this.walksAway = false,
    this.failed,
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

  /// Whether this way is what walking away from the window does — a press
  /// outside it, Escape: a cancel that changes nothing. A window none of
  /// whose ways is that stands until one is pressed ([askOfAnUnreadCel]).
  final bool walksAway;

  /// What the window says where [press] did not take — its title, in the
  /// place of the one it opened with: one whose press can answer false
  /// says it. 🗣️관제 12-18 20:0x (투명화 원칙 — 조용히는 앱이 풀었을
  /// 때만): a read again that failed left the window as it stood, which
  /// told no one it had been tried.
  final String? failed;
}

/// 🚨THE window a cel whose picture would not read opens — an edit's, an
/// export's and a save's alike: WHAT would not read ([what], its places as
/// every notice names a cel), WHY ([why]) and the ways out ([ways]), left to
/// right.
///
/// 🗣️유저 12-16 (an-export-goes-out-without-a-cel-it-could-not-read-a-moment
/// -Q1): 「투명하게 공개하고 선택지 주는게 중요 … 해당 상황 메시지로 알리고
/// … 뭘 못읽었는지는 메시지창에서 표시」 — the app solved nothing here (it
/// read again already), so it says what it could not do and lets the
/// person choose.
///
/// A window none of whose [ways] walks away ([UnreadCelWay.walksAway]) —
/// an export's, where walking away would answer nothing it asked — stands
/// until one is pressed ([showDialogVerb]).
Future<void> askOfAnUnreadCel(
  BuildContext context, {
  required List<String> what,
  required String why,
  required List<UnreadCelWay> ways,
}) => askOfAPicture(context, (
  title: AppText.strings.unreadCelTitle,
  why: why,
  heading: AppText.strings.unreadCelHeading,
  what: what,
), ways);

/// What the window of a picture not had says: its [title], [why], and
/// [what] listed under [heading] — no list where it names none.
typedef PictureNotHad = ({
  String title,
  String why,
  String heading,
  List<String> what,
});

/// The window of a picture the app could not have ([askOfAnUnreadCel]) or
/// could not draw (`askOfARefusedFrame`): what it [says] and its [ways].
///
/// Asked by Windows once the screen went ([LostScreen]), as every door a
/// save asks through then is ([askedWithWindows]).
Future<void> askOfAPicture(
  BuildContext context,
  PictureNotHad says,
  List<UnreadCelWay> ways,
) => LostScreen.hasGone
    ? _askedOfWithWindows(says, ways)
    : showDialogVerb<bool>(
        context,
        (context) => _PictureWindow(says, ways),
        staysUntilAnswered: !ways.any((way) => way.walksAway),
      );

/// [askOfAPicture] asked by Windows: the [ways] this picture has as its
/// buttons, and asked again under what a press that did not take says
/// ([UnreadCelWay.failed]).
Future<void> _askedOfWithWindows(
  PictureNotHad says,
  List<UnreadCelWay> ways,
) async {
  final open = [
    for (final way in ways)
      if (way.press case final press?) (way: way, press: press),
  ];
  var title = says.title;
  while (true) {
    final pressed = await askedWithWindows(
      title,
      says.why,
      [
        if (says.what.isNotEmpty)
          NoticeDetails(says.what, heading: says.heading),
      ],
      [for (final (:way, press: _) in open) way.label],
    );
    if (pressed < 0) {
      return;
    }
    final (:way, :press) = open[pressed];
    if (await press()) {
      return;
    }
    title = way.failed ?? title;
  }
}

/// The [cels] a window asks of and its ways act on, all alike: the hand
/// that acts on them ([coordinator]) and the history of their steps
/// ([history]).
abstract base class CelsAskedOf {
  const CelsAskedOf(
    this.coordinator, {
    this.cacheInvalidationSink,
    this.history,
  });

  final BrushFrameEditingCoordinator coordinator;
  final CacheInvalidationSink? cacheInvalidationSink;
  final HistoryManager? history;

  Iterable<BrushFrameKey> get cels;

  /// A cel named as the store names it — a 겸용 row's, its group's.
  BrushFrameKey _named(BrushFrameKey cel) =>
      coordinator.frameStore.canonicalKeyOf(cel);

  /// What 기록에서 되살리기 puts back on each: the picture its steps last
  /// left of it, where the history holds it in RAM
  /// ([HistoryManager.heldPictureOf]) — null unless it holds every one.
  Map<BrushFrameKey, BitmapSurface>? get heldPictures {
    final history = this.history;
    if (history == null) {
      return null;
    }
    final held = <BrushFrameKey, BitmapSurface>{};
    for (final cel in cels) {
      final picture = history.heldPictureOf(cel, canonical: _named);
      // 🚨Held, and read now: a tile of it whose slot the engine let go
      // reads bytes on disk, which would not read as the cel's own would
      // not. ↩️Put back so (검증/서피스 12-18 16:24), the cel stood white
      // and its next stroke went with no word.
      if (picture == null ||
          coordinator.frameStore.whyItWouldNotReadNow(cel, picture) != null) {
        return null;
      }
      held[cel] = picture;
    }
    return held;
  }

  /// Whether the history has a step of every one — so a greyed
  /// 기록에서 되살리기 says it holds them on disk, not that it has none.
  bool get historyHasStepsOfThem => cels.every(
    (cel) => history?.hasStepsOf(cel, canonical: _named) ?? false,
  );

  /// 기록에서 되살리기, of every one: true once each is its picture.
  bool takeHeld(Map<BrushFrameKey, BitmapSurface> pictures) => _madeOf([
    for (final MapEntry(key: cel, value: picture) in pictures.entries)
      coordinator.takeHeldPicture(
        cel,
        picture,
        cacheInvalidationSink: cacheInvalidationSink,
      ),
  ]);

  /// Whether a way [took] of every one — the project told it has an edit to
  /// save ([HistoryManager.noteAnEditWithNoStep]) where it took of any.
  bool _madeOf(List<bool> took) {
    if (took.contains(true)) {
      history?.noteAnEditWithNoStep();
    }
    return !took.contains(false);
  }

  /// 초기화, of every one — and its steps let go of
  /// ([HistoryManager.cutStepsOf]): 🗣️-Q4 a (유저 12-18: 「초기화는 그 셀
  /// 기록을 끊음」), so no undo brings the picture back, as its tooltip
  /// says.
  void startBlank() {
    for (final cel in cels) {
      coordinator.startBlank(cel, cacheInvalidationSink: cacheInvalidationSink);
      history?.cutStepsOf(cel, canonical: _named);
    }
    history?.noteAnEditWithNoStep();
  }
}

/// The cels one edit reaches whose pictures would not read, each with its
/// refusal ([misses] — why, and which file kept it) — what the edit's
/// window ([askOfAnEditOfUnreadCels]) asks of, and its ways act on.
final class UnreadCelsOfAnEdit extends CelsAskedOf {
  const UnreadCelsOfAnEdit(
    super.coordinator,
    this.misses, {
    super.cacheInvalidationSink,
    super.history,
    this.projectFile,
  });

  /// Those of [cels], all the edit reaches, that would not read this moment
  /// ([BrushFrameEditingCoordinator.whyAnEditOfItIsRefused]) — none, and the
  /// edit may begin ([anEditMayBegin]).
  UnreadCelsOfAnEdit.among(
    BrushFrameEditingCoordinator coordinator,
    Iterable<BrushFrameKey> cels, {
    CacheInvalidationSink? cacheInvalidationSink,
    HistoryManager? history,
    String? projectFile,
  }) : this(
         coordinator,
         {
           for (final cel in cels)
             cel: ?coordinator.whyAnEditOfItIsRefused(cel),
         },
         cacheInvalidationSink: cacheInvalidationSink,
         history: history,
         projectFile: projectFile,
       );

  final Map<BrushFrameKey, CelUnreadableNow> misses;

  @override
  Iterable<BrushFrameKey> get cels => misses.keys;

  /// The project file the session last saved or opened — where
  /// 마지막 저장 판 불러오기 reads each ([lastSavedOfThem]); null where it
  /// has none.
  final String? projectFile;

  /// What 마지막 저장 판 불러오기 takes of each: the picture [projectFile]
  /// last saved of it ([BrushFrameEditingCoordinator.lastSaved]) — null
  /// unless it holds every one.
  ///
  /// ↩️Till 12-18 the window handed none, the store's door
  /// (`BrushFrameEditingCoordinator.takeLastSaved`, 12-16) asked by no one:
  /// the way stood greyed, 「never saved」, over a cel the file had just
  /// saved (검증/서피스 12-18 16:24, ③).
  Future<Map<BrushFrameKey, LastSavedCel>?> lastSavedOfThem() async {
    final file = projectFile;
    if (file == null) {
      return null;
    }
    final saved = <BrushFrameKey, LastSavedCel>{};
    for (final cel in misses.keys) {
      final its = await coordinator.lastSaved(cel, projectFile: file);
      if (its == null) {
        return null;
      }
      saved[cel] = its;
    }
    return saved;
  }

  /// 마지막 저장 판 불러오기, of every one ([lastSavedOfThem]): true once
  /// each is its picture.
  Future<bool> takeLastSaved(
    Map<BrushFrameKey, LastSavedCel> saved,
  ) async => _madeOf([
    for (final MapEntry(key: cel, value: its) in saved.entries)
      await coordinator.takeLastSaved(
        cel,
        its,
        cacheInvalidationSink: cacheInvalidationSink,
      ),
  ]);

  /// 다시 읽기, of every one: true once all of them read.
  Future<bool> readAgain() async => ![
    for (final cel in cels)
      await coordinator.readAgain(
        cel,
        cacheInvalidationSink: cacheInvalidationSink,
      ),
  ].contains(false);

  /// The window's one sentence of why they would not read
  /// ([unreadCelWhyWords]).
  String get whyWords => unreadCelWhyWords(misses.values);
}

/// The [cels] of a frame whose pictures read and are not what was saved
/// ([BrushFrameStore.isNotAsSaved]) — what [askOfCelsNotAsSaved] asks of,
/// and its ways act on.
final class CelsNotAsSaved extends CelsAskedOf {
  const CelsNotAsSaved(
    super.coordinator,
    this.cels, {
    super.cacheInvalidationSink,
    super.history,
  });

  @override
  final List<BrushFrameKey> cels;

  /// 그대로 쓰기, of every one
  /// ([BrushFrameEditingCoordinator.takeAsItReads]): true once each is the
  /// cel's own.
  bool takeAsTheyRead() => _madeOf([
    for (final cel in cels)
      coordinator.takeAsItReads(
        cel,
        cacheInvalidationSink: cacheInvalidationSink,
      ),
  ]);
}

/// The window's one sentence of why [misses] would not read: of the cel
/// that says the most — ⚠️공통's choice (12-16): 「gone」 over 「busy」, as a
/// file that is gone does not come back by waiting, and a sentence of
/// 「busy」 would let the person wait for it, 「torn」 over it for the same —
/// the first of them, and the file it was kept in (브러시/렌더링,
/// `CelKeptIn`, 12-17).
String unreadCelWhyWords(Iterable<CelUnreadableNow> misses) {
  CelUnreadableNow? first(CelReadMiss why) =>
      misses.where((miss) => miss.why == why).firstOrNull;
  final said =
      first(CelReadMiss.gone) ?? first(CelReadMiss.torn) ?? misses.first;
  final strings = AppText.strings;
  return switch ((said.keptIn, said.why)) {
    (CelKeptIn.projectFile, CelReadMiss.gone) => strings.unreadCelFileGone,
    (CelKeptIn.projectFile, CelReadMiss.busy) => strings.unreadCelFileBusy,
    (CelKeptIn.projectFile, CelReadMiss.torn) => strings.unreadCelFileTorn,
    (CelKeptIn.runsRoom || CelKeptIn.history, CelReadMiss.gone) =>
      strings.unreadCelRoomGone,
    (CelKeptIn.runsRoom || CelKeptIn.history, _) => strings.unreadCelRoomBusy,
    (CelKeptIn.movie, CelReadMiss.gone) => strings.unreadCelMovieGone,
    (CelKeptIn.movie, _) => strings.unreadCelMovieUnread,
  };
}

/// 🚨WHETHER AN EDIT MAY BEGIN — the one question every edit's entrance asks
/// as it begins, of every cel it reaches ([UnreadCelsOfAnEdit.among]): the
/// canvas's (`BrushCanvasPanel.anEditMayBegin`) and a sheet's
/// (`aSheetEditMayBegin`). False where a picture of one would not read this
/// moment, the window up over the [unread] ([askOfAnEditOfUnreadCels]) and
/// the edit refused; [answered] once it is down.
///
/// 관제 (card an-edit-can-start-from-an-empty-cel-when-its-room-file-
/// misses-a-read): 「빈 셀로 시작하지 않고, 편집을 거절하고 알립니다」 —
/// asked at the press, as the reference row's rasterize is
/// (`_EditorCanvasAreaState._strokeNeedsCel`), so nothing of the edit
/// shows before the answer.
///
/// [context] null: whoever asks has gone, and has no window to put up — the
/// edit is refused all the same.
bool anEditMayBegin(
  BuildContext? context,
  UnreadCelsOfAnEdit unread, {
  Map<BrushFrameKey, String> Function(Iterable<BrushFrameKey> cels)? celsNamed,
  VoidCallback? answered,
}) {
  if (unread.misses.isEmpty) {
    return true;
  }
  if (context != null) {
    unawaited(
      askOfAnEditOfUnreadCels(
        context,
        unread: unread,
        what: [...?celsNamed?.call(unread.cels).values],
      ).then((_) => answered?.call()),
    );
  }
  return false;
}

/// 🚨THE window an edit of cels whose pictures would not read puts up —
/// every edit's alike, asked as it begins
/// ([BrushFrameEditingCoordinator.whyAnEditOfItIsRefused]) of every cel it
/// reaches: [unread] those that would not, [what] their names, and the
/// edit's ways ([waysToDrawOnAnUnreadCel]) act on them all. The edit itself
/// is refused — 「다시 읽기」 leaves the pictures read for the next one.
///
/// One at a time: an edit that asks while the window is up
/// ([_anEditAsks]) puts up no second over it.
Future<void> askOfAnEditOfUnreadCels(
  BuildContext context, {
  required UnreadCelsOfAnEdit unread,
  required List<String> what,
}) async {
  if (_anEditAsks) {
    return;
  }
  _anEditAsks = true;
  try {
    final held = unread.heldPictures;
    final saved = await unread.lastSavedOfThem();
    if (!context.mounted) {
      return;
    }
    await askOfAnUnreadCel(
      context,
      what: what,
      why: unread.whyWords,
      ways: waysToDrawOnAnUnreadCel(
        readAgain: unread.readAgain,
        takeLastSaved: saved == null
            ? null
            : () => unread.takeLastSaved(saved),
        takeHeld: held == null ? null : () => unread.takeHeld(held),
        historyHoldsThemOnDisk: unread.historyHasStepsOfThem,
        startBlank: unread.startBlank,
      ),
    );
  } finally {
    _anEditAsks = false;
  }
}

/// THE window of pictures that read and are not what was saved
/// ([CelsNotAsSaved]), up from the canvas's warning of them
/// (`UnreadCelsPill`): [what] they are named, and what a person can make of
/// them — 🗣️a-torn-picture-in-the-project-file-stops-every-save-Q1 (유저
/// 2026-12-25: 「보여 주고 알린다」): keep them as they read, bring them back
/// from the history, or begin them again.
Future<void> askOfCelsNotAsSaved(
  BuildContext context, {
  required CelsNotAsSaved cels,
  required List<String> what,
}) {
  final strings = AppText.strings;
  final held = cels.heldPictures;
  return askOfAPicture(
    context,
    (
      title: strings.changedCelTitle,
      why: strings.changedCelWhy,
      heading: strings.changedCelHeading,
      what: what,
    ),
    [
      UnreadCelWay(
        label: strings.commonCancel,
        key: const ValueKey<String>('unread-cel-cancel'),
        tooltip: strings.changedCelCancelTip,
        press: () async => true,
        walksAway: true,
      ),
      _resetWay(cels.startBlank, tooltip: strings.changedCelResetTip),
      _fromHistoryWay(
        held == null ? null : () => cels.takeHeld(held),
        historyHoldsThemOnDisk: cels.historyHasStepsOfThem,
      ),
      UnreadCelWay(
        label: strings.changedCelAsItIs,
        key: const ValueKey<String>('unread-cel-as-it-is'),
        tooltip: strings.changedCelAsItIsTip,
        emphasis: AppWindowActionEmphasis.primary,
        press: () async => cels.takeAsTheyRead(),
        failed: strings.unreadCelStillUnread,
      ),
    ],
  );
}

/// 초기화, in a window of pictures. ⛔Danger, as every answer that throws
/// work away wears it (`ConfirmChoice.emphasis`): the picture goes.
UnreadCelWay _resetWay(
  void Function() startBlank, {
  required String tooltip,
}) => UnreadCelWay(
  label: AppText.strings.unreadCelReset,
  key: const ValueKey<String>('unread-cel-reset'),
  tooltip: tooltip,
  emphasis: AppWindowActionEmphasis.danger,
  press: () async {
    startBlank();
    return true;
  },
);

/// 기록에서 되살리기, in a window of pictures — always there: [takeHeld]
/// null where the history holds none of them in RAM, its tooltip saying
/// whether it holds them on disk ([historyHoldsThemOnDisk]) or not at all.
UnreadCelWay _fromHistoryWay(
  bool Function()? takeHeld, {
  required bool historyHoldsThemOnDisk,
}) {
  final strings = AppText.strings;
  return UnreadCelWay(
    label: strings.unreadCelFromHistory,
    key: const ValueKey<String>('unread-cel-from-history'),
    tooltip: switch ((takeHeld, historyHoldsThemOnDisk)) {
      (_?, _) => strings.unreadCelFromHistoryTip,
      (null, true) => strings.unreadCelHistoryOnDiskTip,
      (null, false) => strings.unreadCelNoHistoryTip,
    },
    press: switch (takeHeld) {
      final take? => () async => take(),
      null => null,
    },
    failed: strings.unreadCelFromHistoryFailed,
  );
}

/// Whether the window of an edit ([askOfAnEditOfUnreadCels]) is up.
bool _anEditAsks = false;

/// The ways out of an edit of a picture that would not read — 🗣️-Q2 (유저
/// 12-16: 「버튼4개. 다시읽기, 대상 그림 마지막 기록 불러오기, 대상 그림
/// 초기화, 취소」): [readAgain], [takeLastSaved] — null where the project
/// file keeps no saved picture of it — [startBlank], and a cancel that
/// changes nothing. ⚠️「대상 그림」 is the window's sentence's, so the
/// buttons do not say it (맡김). And [takeHeld] — 🗣️-Q4 a (유저 12-18:
/// 「기록에서 되살리기 버튼」), always there: null where the history holds
/// no picture of it in RAM, its tooltip saying whether it holds one on
/// disk ([historyHoldsThemOnDisk]) or none.
List<UnreadCelWay> waysToDrawOnAnUnreadCel({
  required Future<bool> Function() readAgain,
  required Future<bool> Function()? takeLastSaved,
  required bool Function()? takeHeld,
  required bool historyHoldsThemOnDisk,
  required void Function() startBlank,
}) {
  final strings = AppText.strings;
  return [
    UnreadCelWay(
      label: strings.commonCancel,
      key: const ValueKey<String>('unread-cel-cancel'),
      tooltip: strings.unreadCelCancelTip,
      press: () async => true,
      walksAway: true,
    ),
    _resetWay(startBlank, tooltip: strings.unreadCelResetTip),
    // ⛔Danger too: what was done to it since its save goes.
    UnreadCelWay(
      label: strings.unreadCelLastSaved,
      key: const ValueKey<String>('unread-cel-last-saved'),
      tooltip: takeLastSaved == null
          ? strings.unreadCelNoLastSavedTip
          : strings.unreadCelLastSavedTip,
      emphasis: AppWindowActionEmphasis.danger,
      press: takeLastSaved,
      failed: strings.unreadCelLastSavedUnread,
    ),
    _fromHistoryWay(takeHeld, historyHoldsThemOnDisk: historyHoldsThemOnDisk),
    UnreadCelWay(
      label: strings.unreadCelReadAgain,
      key: const ValueKey<String>('unread-cel-read-again'),
      tooltip: strings.unreadCelReadAgainToDraw,
      emphasis: AppWindowActionEmphasis.primary,
      press: readAgain,
      failed: strings.unreadCelStillUnread,
    ),
  ];
}

/// The ways past a picture that would not read, for a run that can go on
/// without it: read it again ([waysToExportPastAnUnreadCel],
/// [waysToSavePastAnUnreadCel]), or leave it out.
typedef WaysPastAnUnreadCel =
    List<UnreadCelWay> Function({
      required Future<bool> Function() readAgain,
      required void Function() leaveOut,
    });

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
      failed: strings.unreadCelStillUnread,
    ),
  ];
}

/// The ways out of a save that met a picture that would not read —
/// 🗣️a-cel-pasted-into-another-project-loses-its-picture-once-its-source-
/// closes-Q1 a (유저 2026-12-23: 「창으로 묻는다(내보내기와 같은 창)」): a
/// cancel that writes nothing, [leaveOut] — the rest saved, the picture
/// unsaved still —, and [readAgain], the save going on with it.
List<UnreadCelWay> waysToSavePastAnUnreadCel({
  required Future<bool> Function() readAgain,
  required void Function() leaveOut,
}) {
  final strings = AppText.strings;
  return [
    UnreadCelWay(
      label: strings.commonCancel,
      key: const ValueKey<String>('unread-cel-cancel'),
      tooltip: strings.unreadCelCancelSaveTip,
      press: () async => true,
      walksAway: true,
    ),
    UnreadCelWay(
      label: strings.unreadCelSaveWithout,
      key: const ValueKey<String>('unread-cel-leave-out'),
      tooltip: strings.unreadCelSaveWithoutTip,
      press: () async {
        leaveOut();
        return true;
      },
    ),
    UnreadCelWay(
      label: strings.unreadCelReadAgain,
      key: const ValueKey<String>('unread-cel-read-again'),
      tooltip: strings.unreadCelReadAgainToSave,
      emphasis: AppWindowActionEmphasis.primary,
      press: readAgain,
      failed: strings.unreadCelStillUnread,
    ),
  ];
}

/// What the app knows of pictures that would not read: the name every
/// window of such a picture gives each, and one's kept bytes read again
/// where they are kept — whether it reads now. The session's answer
/// (`UnreadPicturesOf`).
abstract interface class UnreadPictures {
  Map<BrushFrameKey, String> namesOf(Iterable<BrushFrameKey> cels);

  Future<bool> readAgain(BrushFrameKey cel);
}

/// 🚨[take] — a press, behind the wait window or not — past a picture it
/// reads that would not read this moment: it stops before it takes or
/// changes anything (a strict read — `CelUnreadableNow`), and the window
/// of such a picture asks of it ([waysToTakePastAnUnreadCel]) —
/// 🗣️an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-
/// read-Q3 a (유저 2026-12-17: 「다시 읽기 = 마저 한다 · 버튼 둘(취소 · 다시
/// 읽기)」): read again where [unread] keeps it, [take] is taken anew
/// through here, carried on to its end; cancelled, nothing changes. So
/// [take] makes its press afresh each time it is called. Every door of a
/// press that reads pictures asks through here — the toolbar's, the colour
/// edit list's, 전체 잘라내기's, the cut tool's, a reference's rasterize,
/// undo and redo. ↩️The miss went to the app's caught errors, the hand
/// told nothing (브러시 0f5c7c43a stopped a copy · cut till this window
/// came). ↩️Each door handed its own way to press anew — five copies of
/// one closure.
///
/// [pastAGoneStep], an undo's or a redo's way on where the copy its step kept
/// is gone ([wayToLetStepsGo]): no read again brings that back.
Future<void> takePastAnUnreadPicture(
  BuildContext context,
  Future<void> Function() take, {
  required UnreadPictures unread,
  UnreadCelWay? pastAGoneStep,
}) async {
  final CelUnreadableNow miss;
  try {
    await take();
    return;
  } on CelUnreadableNow catch (unreadNow) {
    miss = unreadNow;
  }
  if (!context.mounted) {
    return;
  }
  final stepIsGone =
      miss.keptIn == CelKeptIn.history && miss.why == CelReadMiss.gone;
  var read = false;
  await askOfAnUnreadCel(
    context,
    what: [...unread.namesOf([miss.cel]).values],
    why: unreadCelWhyWords([miss]),
    ways: waysToTakePastAnUnreadCel(
      readAgain: () async => read = await unread.readAgain(miss.cel),
      pastAGoneStep: stepIsGone ? pastAGoneStep : null,
    ),
  );
  if (read && context.mounted) {
    await takePastAnUnreadPicture(
      context,
      take,
      unread: unread,
      pastAGoneStep: pastAGoneStep,
    );
  }
}

/// 실행 취소 기록 지우기 — or, with [undo] false, 다시 실행 기록 지우기: the
/// steps left that way [letGo], the drawing as it stands
/// (`HistoryManager.letGoOfWhatIsLeft`).
///
/// 🗣️an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read-Q5
/// a (유저 2026-12-18: 「이 걸음 버리기같은건 유저입장에서 뭔지 모르겟으니
/// 아는단어로」): named by the words the menus and the memory tab have for it.
/// ⛔Danger, as every way that loses work is ([_resetWay]).
UnreadCelWay wayToLetStepsGo({
  required bool undo,
  required VoidCallback letGo,
}) {
  final strings = AppText.strings;
  return UnreadCelWay(
    label: undo ? strings.unreadCelClearUndo : strings.unreadCelClearRedo,
    key: const ValueKey<String>('unread-cel-clear-history'),
    tooltip: undo
        ? strings.unreadCelClearUndoTip
        : strings.unreadCelClearRedoTip,
    emphasis: AppWindowActionEmphasis.danger,
    press: () async {
      letGo();
      return true;
    },
  );
}

/// The ways out of a take — a copy, a cut, … — that met a picture that would
/// not read — 🗣️an-edit-can-start-from-an-empty-cel-when-its-room-file-
/// misses-a-read-Q3 a (유저 2026-12-17: 「다시 읽기 = 마저 한다 · 버튼 둘(취소
/// · 다시 읽기)」): a cancel that changes nothing — the clipboard, the cels,
/// the references as they were —, and [readAgain], the take carried on to
/// its end once it reads. ⛔No 초기화 or last saved: a take only reads, and
/// is no door to changing the picture it reads. And [pastAGoneStep] where the
/// copy a step kept is gone ([takePastAnUnreadPicture]).
List<UnreadCelWay> waysToTakePastAnUnreadCel({
  required Future<bool> Function() readAgain,
  UnreadCelWay? pastAGoneStep,
}) {
  final strings = AppText.strings;
  return [
    UnreadCelWay(
      label: strings.commonCancel,
      key: const ValueKey<String>('unread-cel-cancel'),
      tooltip: strings.unreadCelCancelTakeTip,
      press: () async => true,
      walksAway: true,
    ),
    ?pastAGoneStep,
    UnreadCelWay(
      label: strings.unreadCelReadAgain,
      key: const ValueKey<String>('unread-cel-read-again'),
      tooltip: strings.unreadCelReadAgainToCarryOn,
      emphasis: AppWindowActionEmphasis.primary,
      press: readAgain,
    ),
  ];
}

class _PictureWindow extends StatefulWidget {
  const _PictureWindow(this.says, this.ways);

  final PictureNotHad says;
  final List<UnreadCelWay> ways;

  @override
  State<_PictureWindow> createState() => _PictureWindowState();
}

class _PictureWindowState extends State<_PictureWindow> {
  /// A press under way: every way waits for it — one read again at a time,
  /// and no reset while it reads.
  bool _pressing = false;

  /// The way pressed last that did not take ([UnreadCelWay.failed]).
  UnreadCelWay? _failed;

  Future<void> _press(UnreadCelWay way, Future<bool> Function() press) async {
    setState(() => _pressing = true);
    var goes = false;
    try {
      goes = await press();
    } finally {
      if (mounted) {
        if (goes) {
          Navigator.of(context).pop(true);
        } else {
          setState(() {
            _pressing = false;
            _failed = way;
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => AppConfirmDialog(
    windowKey: const ValueKey<String>('unread-cel-window'),
    title: _failed?.failed ?? widget.says.title,
    message: widget.says.why,
    // The list IS what the window is about (「뭘 못읽었는지는
    // 메시지창에서 표시」), so it starts open (`DetailsDisclosure`).
    details: [
      if (widget.says.what.isNotEmpty)
        NoticeDetails(
          widget.says.what,
          heading: widget.says.heading,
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
            final press? when !_pressing =>
              () => unawaited(_press(way, press)),
            _ => null,
          },
        ),
    ],
  );
}
