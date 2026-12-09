import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../../models/import/import_warning.dart';
import '../../models/user_sheet_form.dart';
import '../../services/persistence/file_type_groups.dart';
import '../../services/sheet_form_file.dart';
import '../../services/sheet_form_library.dart';
import '../menu/opened_files_door.dart' show OpenedFilesDoor;
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart';
import 'app_confirm_dialog.dart' show showAppNotice;
import 'folder_pick_flow.dart';
import 'settings_file_export.dart';

/// The company paper file [name], holding [bytes], brought into [papers]
/// (I-197) — what to say of it: the paper it added, or why the file is not
/// one.
///
/// ONE way in for a paper file, wherever it comes from: the one door
/// (「파일 열기」, a drop) and the paper list's 「서식 불러오기…」.
/// A paper of an id this device keeps comes in in its place, fitted again
/// ([SheetFormLibrary.keep]).
Future<String> bringSheetFormFile(
  SheetFormLibrary papers,
  String name,
  Uint8List bytes,
) async {
  final SheetFormFile file;
  try {
    file = decodeSheetFormFile(utf8.decode(bytes, allowMalformed: true));
  } on ImportRefusal catch (refusal) {
    return refusal.reason.textFor(AppText.language);
  }
  final kept = await papers.keep(file.form, picture: file.picture);
  return AppText.strings.sheetFormBrought(kept.name);
}

/// [form] put in the person's hands as the file it leaves this device in
/// (`.anisheet`), by the door every settings file leaves by — nothing where
/// its picture is gone.
///
/// 🗣️I-197 (유저 2026-12-07): 「물론 브러시 프리셋처럼 이거도 개별로
/// 내보내기 가능」.
Future<void> exportSheetForm(
  BuildContext context,
  SheetFormLibrary papers,
  UserSheetForm form,
) async {
  final file = await papers.fileOf(form);
  if (file == null || !context.mounted) {
    return;
  }
  await handSettingsFileToUser(
    context,
    name: form.name,
    type: FileTypeGroups.anicelSheetForm,
    contents: () => encodeSheetFormFile(file),
  );
}

/// 「서식 불러오기…」: the paper files the person picks, brought into
/// [papers] ([bringSheetFormFile]) and what each said shown.
Future<void> pickSheetFormFiles(
  BuildContext context,
  SheetFormLibrary papers,
) async {
  final picked = await pickFileGrantsForUser(
    context,
    supportedExtensions: const [anicelSheetFormExtension],
    allowMultiple: true,
    acceptsDocuments: true,
  );
  final said = [
    for (final grant in picked)
      switch (await OpenedFilesDoor.readGrantedFile(grant)) {
        (:final name, bytes: null) => AppText.strings.imUnreadable(name),
        (:final name, :final bytes?) => await bringSheetFormFile(
          papers,
          name,
          bytes,
        ),
      },
  ];
  if (said.isEmpty || !context.mounted) {
    return;
  }
  await showAppNotice(
    context,
    title: AppText.strings.commonNotice,
    message: said.join('\n'),
    windowKey: const ValueKey<String>('sheet-form-import-notice'),
  );
}
