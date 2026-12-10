import 'dart:async';

import 'package:flutter/material.dart';

import '../dialogs/app_confirm_dialog.dart' show showAppNotice;
import '../dialogs/behind_the_wait_window.dart' show bringBehindTheWaitWindow;
import '../theme/app_theme.dart';
import '../widgets/panel_flyout.dart';
import 'app_strings.dart';
import 'canvas_letter_faces.dart';
import 'imported_fonts.dart';

/// THE FACES WORDS CAN BE SET IN, AS ONE LIST: the app's own two, in the
/// order it reads them, and under them the ones the project on screen
/// carries and the ones this device was brought — picked, brought and taken
/// away from the one list, wherever a face is picked.
///
/// 🗣️유저 2026-10-06, the drawing taken: 「글꼴 ＋」 over the faces, a delete
/// on each one brought — and 「유저가 알아서 자기가 가지고있는 글꼴 넣는게
/// 아니야?」: the ＋ picks a FILE.
///
/// 🗣️I-215 (유저 2026-12-10, of the conte paper's font): 「폰트 목록은 앱이
/// 이미 가진 폰트 고르기(텍스트 툴 등)가 있으면 그 위젯 그대로」 — the text
/// tool's list became this, and the conte's format window picks from it.
class LetterFaceList {
  const LetterFaceList({
    required this.keyPrefix,
    required this.fonts,
    required this.onPicked,
    this.warningOf,
  });

  /// What every row's key begins with — the picker's own name.
  final String keyPrefix;

  /// The faces brought and carried; null lists the app's own alone.
  final ImportedFonts? fonts;

  /// A face picked: null for the app's first.
  final ValueChanged<String?> onPicked;

  /// What the picker has to say of a family's row, said in place of the
  /// list's own (the conte's PDF, I-215) — null where it has nothing.
  final String? Function(String family)? warningOf;

  static const List<String?> _appFaces = [
    null,
    ...AppTypography.bundledFallback,
  ];

  /// What a list and its button call [family].
  static String nameOf(String? family) =>
      family ?? AppTypography.bundledFamily;

  /// The list, as it is when it OPENS, [inUse] lit.
  List<PanelFlyoutEntry> entries(
    BuildContext context, {
    required ({String? value, bool mixed}) inUse,
  }) {
    final strings = AppText.strings;
    final fonts = this.fonts;
    final brought = fonts?.families ?? const <ImportedFontFamily>[];
    final carried = fonts?.carriedFamilies ?? const <String>[];
    bool isInUse(String? family) => !inUse.mixed && family == inUse.value;
    return [
      PanelFlyoutHeader(
        strings.textToolFont,
        action: fonts == null
            ? null
            : PanelFlyoutRowAction(
                keyValue: '$keyPrefix-font-import',
                icon: Icons.add,
                tooltip: strings.textToolFontImport,
                does: PanelFlyoutActionDoes.adds,
                onPressed: () => unawaited(_bring(context, fonts)),
              ),
      ),
      for (final family in _appFaces)
        PanelFlyoutItem(
          keyValue: '$keyPrefix-font-${nameOf(family)}',
          label: nameOf(family),
          selected: isInUse(family),
          onSelected: () => _pick(family),
        ),
      // The face in use is nobody's — not this device's, not the project's:
      // it is named, as the one in use, and says what that means. There is
      // nothing of it to pick.
      if (!inUse.mixed &&
          !CanvasLetterFaces.isAppFace(inUse.value) &&
          !carried.contains(inUse.value) &&
          !brought.any((family) => family.name == inUse.value))
        PanelFlyoutItem(
          keyValue: '$keyPrefix-font-${inUse.value}',
          label: inUse.value!,
          selected: true,
          warning: strings.textToolFontNotOnThisDevice,
        ),
      if (fonts != null) ...[
        ..._ofTheProject(fonts, carried, isInUse),
        ..._ofTheDevice(fonts, brought, isInUse),
      ],
    ];
  }

  /// The fonts registered with THE PROJECT ON SCREEN, under their own
  /// heading — none of either, for a project that carries none.
  ///
  /// 🗣️유저 2026-10-06: 「뺄때까지 두는게 맞지않나 싶은데. 글꼴을 사실상
  /// 등록하는거잖아」 — so they are listed as the project's own, and each
  /// row has the taking of it out.
  List<PanelFlyoutEntry> _ofTheProject(
    ImportedFonts fonts,
    List<String> carried,
    bool Function(String? family) isInUse,
  ) => _group(AppText.strings.textToolFontsOfProject, [
    for (final family in carried)
      _familyRow(family, selected: isInUse(family), (
        keyValue: '$keyPrefix-project-font-$family',
        // Registered, and its bytes are nowhere this device can read: it is
        // the project's all the same, and says why its letters show in
        // another face.
        warning: CanvasLetterFaces.current.holds(family)
            ? null
            : AppText.strings.textToolFontNotOnThisDevice,
        action: PanelFlyoutRowAction(
          keyValue: '$keyPrefix-project-font-$family-take-out',
          icon: Icons.remove,
          tooltip: AppText.strings.textToolFontTakeOut,
          does: PanelFlyoutActionDoes.deletes,
          onPressed: () => fonts.takeOutOfProject(family),
        ),
      )),
  ]);

  /// The fonts THIS DEVICE was brought, under their own heading — none of
  /// either, on a device that was brought none.
  List<PanelFlyoutEntry> _ofTheDevice(
    ImportedFonts fonts,
    List<ImportedFontFamily> brought,
    bool Function(String? family) isInUse,
  ) => _group(AppText.strings.textToolFontsOfDevice, [
    for (final family in brought)
      _familyRow(family.name, selected: isInUse(family.name), (
        keyValue: '$keyPrefix-font-${family.name}',
        warning: family.ridesInEditedDocuments
            ? null
            : AppText.strings.textToolFontStaysOnThisDevice,
        action: PanelFlyoutRowAction(
          keyValue: '$keyPrefix-font-${family.name}-delete',
          icon: Icons.delete_outline,
          tooltip: AppText.strings.textToolFontDelete,
          does: PanelFlyoutActionDoes.deletes,
          onPressed: () => unawaited(fonts.delete(family.name)),
        ),
      )),
  ]);

  /// One [family]'s row, as its [group] words it: picked by a press, with
  /// the one thing the group's rows do — and the word the list's user has
  /// on it ([warningOf]) before the group's own.
  PanelFlyoutItem _familyRow(
    String family,
    _GroupsWord group, {
    required bool selected,
  }) => PanelFlyoutItem(
    keyValue: group.keyValue,
    label: family,
    selected: selected,
    warning: warningOf?.call(family) ?? group.warning,
    onSelected: () => _pick(family),
    actions: [group.action],
  );

  /// A GROUP of the list: [rows] under their own [heading], a rule above
  /// it — and nothing at all, heading and rule included, where there are
  /// no rows to stand under them.
  static List<PanelFlyoutEntry> _group(
    String heading,
    List<PanelFlyoutItem> rows,
  ) => [
    if (rows.isNotEmpty) ...[
      const PanelFlyoutDivider(),
      PanelFlyoutHeader(heading),
    ],
    ...rows,
  ];

  /// [family] picked — and READ now, where it is one this device holds and
  /// the engine has not been handed ([CanvasLetterFaces.sendFor]).
  ///
  /// A face is read when letters are first asked for in it, and with nothing
  /// set in it yet nothing asks until words are: they would find themselves
  /// measured in another face, and waiting. Picked is when it is known to
  /// be wanted.
  void _pick(String? family) {
    CanvasLetterFaces.current.sendFor(family);
    onPicked(family);
  }

  /// The ＋: picks a file and brings it as a font — and the face brought is
  /// the face picked, for the ＋ stands in the list a face is picked from.
  ///
  /// What it says is what every door a font comes in through says
  /// ([ImportedFonts.noticeOf]) — and its row in the list says it from then
  /// on.
  Future<void> _bring(BuildContext context, ImportedFonts fonts) async {
    final outcome = await fonts.importFromFile(
      behind: <T>(bring) => bringBehindTheWaitWindow(context, bring),
    );
    final family = outcome.family;
    if (family != null) {
      _pick(family);
    }
    final notice = fonts.noticeOf(outcome);
    if (notice != null && context.mounted) {
      await showAppNotice(
        context,
        title: AppText.strings.commonNotice,
        message: notice,
      );
    }
  }
}

/// What a group of the list says of one family's row: its key, the group's
/// own warning on it, and the one thing the group's rows do.
typedef _GroupsWord = ({
  String keyValue,
  String? warning,
  PanelFlyoutRowAction action,
});
