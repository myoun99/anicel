import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../../models/media_asset.dart'
    show imageFileExtensions, mediaFileNameParts, pdfFileExtensions;
import '../../models/user_sheet_form.dart';
import '../../services/persistence/file_type_groups.dart';
import '../../services/persistence/folder_grant.dart';
import '../../services/persistence/provider_documents.dart';
import '../../services/preset_file.dart' show presetFileExtensions;
import '../../services/sheet_form_library.dart';
import '../../services/sheet_form_library_service.dart';
import '../text/app_strings.dart';
import 'app_confirm_dialog.dart' show showAppNotice;
import 'folder_pick_flow.dart';
import 'preset_file_doors.dart';
import 'sheet_form_fitting_window.dart';

/// The company papers of [papers] (I-197), as a preset file reaches them. A
/// paper of an id this device keeps comes in in its place, fitted again
/// ([SheetFormLibrary.keep]).
PresetShelf sheetFormShelf(SheetFormLibrary papers) => presetShelf(
  SheetFormLibraryService.indexEntry,
  read: sheetFormsInSettingsFile,
  keep: (brought) async => [
    for (final (:form, :picture) in brought)
      AppText.strings.sheetFormBrought(
        (await papers.keep(form, picture: picture)).name,
      ),
  ],
);

/// The picture [form] — as [papers] keeps it — was kept on, or null, the
/// person told that it could not be read.
Future<Uint8List?> _pictureOf(
  BuildContext context,
  SheetFormLibrary papers,
  UserSheetForm form,
) async {
  final picture = await papers.pictureOf(form);
  if (picture == null && context.mounted) {
    await showAppNotice(
      context,
      title: AppText.strings.commonNotice,
      message: AppText.strings.imUnreadable(form.name),
    );
  }
  return picture;
}

/// [form], as [papers] keeps it, put in the person's hands as a preset file.
///
/// 🗣️I-197 (유저 2026-12-07): 「물론 브러시 프리셋처럼 이거도 개별로
/// 내보내기 가능」.
Future<void> exportSheetForm(
  BuildContext context,
  SheetFormLibrary papers,
  UserSheetForm form,
) async {
  final picture = await _pictureOf(context, papers, form);
  if (picture == null || !context.mounted) {
    return;
  }
  await handPresetFileToUser(
    context,
    name: form.name,
    kind: AppText.strings.presetKindSheetForm,
    contents: () => sheetFormSettingsFile(form, picture),
  );
}

/// 「서식 불러오기…」: the files the person picks — a preset file brought onto
/// [shelves] ([bringPickedPresetFiles]); a picture or a PDF fitted into a
/// paper of [papers], one 「서식 맞추기」 after another (🗣️I-197-Q2, 유저
/// 2026-12-09: 「그림 + PDF」), as [fitting] reads it.
Future<void> pickSheetFormFiles(
  BuildContext context,
  SheetFormLibrary papers, {
  required SheetFormFitting fitting,
  required List<PresetShelf> shelves,
}) async {
  final picked = await pickFileGrantsForUser(
    context,
    supportedExtensions: const [
      ...presetFileExtensions,
      ...imageFileExtensions,
      ...pdfFileExtensions,
    ],
    allowMultiple: true,
    acceptsDocuments: true,
  );
  bool isPresetFile(FolderGrant grant) =>
      openedAs(_nameOf(grant)) == OpenedAs.preset;
  if (context.mounted) {
    await bringPickedPresetFiles(
      context,
      shelves,
      picked.where(isPresetFile),
    );
  }
  for (final grant in picked.where((grant) => !isPresetFile(grant))) {
    if (!context.mounted) {
      return;
    }
    await _fitPicked(context, papers, grant, fitting: fitting);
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
  required SheetFormFitting fitting,
}) async {
  final name = mediaFileNameParts(_nameOf(grant)).name;
  Future<void> fit(String source) => showSheetFormFitting(
    context,
    papers: papers,
    fitting: fitting,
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

/// 「다시 맞추기…」: [form], as [papers] keeps it, fitted again on the picture
/// it was kept on.
Future<void> refitSheetForm(
  BuildContext context,
  SheetFormLibrary papers,
  UserSheetForm form, {
  required SheetFormFitting fitting,
}) async {
  if (await _pictureOf(context, papers, form) == null || !context.mounted) {
    return;
  }
  await showSheetFormFitting(
    context,
    papers: papers,
    fitting: fitting,
    source: papers.paperOf(form).form.picture,
    sourceName: form.name,
    form: form,
  );
}
