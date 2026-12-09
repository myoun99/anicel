import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../../models/import/import_warning.dart';
import '../../models/media_asset.dart'
    show imageFileExtensions, mediaFileNameParts, pdfFileExtensions;
import '../../models/user_sheet_form.dart';
import '../../services/media/media_byte_source.dart' show HoldMediaBytes;
import '../../services/persistence/file_type_groups.dart';
import '../../services/persistence/folder_grant.dart';
import '../../services/persistence/provider_documents.dart';
import '../../services/sheet_form_file.dart';
import '../../services/sheet_form_library.dart';
import '../menu/opened_files_door.dart' show OpenedFilesDoor;
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart';
import 'app_confirm_dialog.dart' show showAppNotice;
import 'folder_pick_flow.dart';
import 'settings_file_export.dart';
import 'sheet_form_fitting_window.dart';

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

/// 「서식 불러오기…」: the files the person picks — a paper file brought into
/// [papers] ([bringSheetFormFile]), what each said shown; a picture or a
/// PDF fitted into a paper, one 「서식 맞추기」 after another (🗣️I-197-Q2,
/// 유저 2026-12-09: 「그림 + PDF」), its bytes read through [hold].
Future<void> pickSheetFormFiles(
  BuildContext context,
  SheetFormLibrary papers, {
  required HoldMediaBytes hold,
}) async {
  final picked = await pickFileGrantsForUser(
    context,
    supportedExtensions: const [
      anicelSheetFormExtension,
      ...imageFileExtensions,
      ...pdfFileExtensions,
    ],
    allowMultiple: true,
    acceptsDocuments: true,
  );
  bool isPaperFile(FolderGrant grant) =>
      openedAs(_nameOf(grant)) == OpenedAs.sheetForm;
  final said = [
    for (final grant in picked.where(isPaperFile))
      switch (await OpenedFilesDoor.readGrantedFile(grant)) {
        (:final name, bytes: null) => AppText.strings.imUnreadable(name),
        (:final name, :final bytes?) => await bringSheetFormFile(
          papers,
          name,
          bytes,
        ),
      },
  ];
  if (said.isNotEmpty && context.mounted) {
    await showAppNotice(
      context,
      title: AppText.strings.commonNotice,
      message: said.join('\n'),
      windowKey: const ValueKey<String>('sheet-form-import-notice'),
    );
  }
  for (final grant in picked.where((grant) => !isPaperFile(grant))) {
    if (!context.mounted) {
      return;
    }
    await _fitPicked(context, papers, grant, hold: hold);
  }
}

/// The name [grant] is known by — its file's, or its document's.
String _nameOf(FolderGrant grant) =>
    ProviderDocuments.nameOf(grant.document?.uri ?? grant.path!);

/// 「서식 맞추기」 on the picture or the PDF [grant] holds, named after its
/// file — read where it lies, or, a document with no path of its own, from
/// the working copy made of it, let go of once the window closes.
Future<void> _fitPicked(
  BuildContext context,
  SheetFormLibrary papers,
  FolderGrant grant, {
  required HoldMediaBytes hold,
}) async {
  final name = mediaFileNameParts(_nameOf(grant)).name;
  Future<void> fit(String source) => showSheetFormFitting(
    context,
    papers: papers,
    hold: hold,
    source: source,
    sourceName: name,
  );
  final path = grant.path;
  if (path != null) {
    await fit(path);
    return;
  }
  final read = await FolderPicker.readOpenedFile(grant.document!.uri);
  try {
    if (context.mounted) {
      await fit(read.path);
    }
  } finally {
    ProviderDocuments.letGo(read.path);
    await FolderPicker.letGoOfStagedCopy((path: read.path, staged: read.staged));
  }
}

/// 「다시 맞추기…」: [form] fitted again on the picture it was kept on.
Future<void> refitSheetForm(
  BuildContext context,
  SheetFormLibrary papers,
  UserSheetForm form, {
  required HoldMediaBytes hold,
}) => showSheetFormFitting(
  context,
  papers: papers,
  hold: hold,
  source: papers.paperOf(form).form.picture,
  sourceName: form.name,
  form: form,
);
