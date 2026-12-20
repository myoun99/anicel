import 'dart:io';

import 'package:flutter/material.dart';

import '../../services/export/received_tdts.dart';
import '../../services/persistence/folder_grant.dart' show FolderGrant;
import '../../services/persistence/provider_documents.dart';
import '../dialogs/app_confirm_dialog.dart';
import '../dialogs/folder_pick_flow.dart';
import '../text/app_strings.dart';
import 'export_plan.dart' show claimedOutputName;

/// The TDTS files handed over that an export puts its timesheets into, each
/// as a tab of its cut's sheet (I-231), with what it was answered as the
/// export was pressed ([askTdtsHandedOver]).
final class TdtsHandedOver {
  const TdtsHandedOver({
    required this.files,
    required this.tab,
    required this.replaces,
  });

  final List<({String path, ReceivedTdts file})> files;

  /// What the tab is called: the label picked — 🗣️유저 2026-12-20: 「탭이름은
  /// 고른라벨. LO연출 이런식으로 문제없음」 — empty for none picked, and each
  /// is called by its cut then, as a file of its own calls it.
  final String tab;

  /// Whether a tab of that name there already gives way to ours.
  final bool replaces;

  /// The file that holds one of [cuts], by name — a 겸용 group's are in one.
  ReceivedTdts? _fileOf(Iterable<String> cuts) {
    final names = {for (final cut in cuts) cut.trim()};
    return files
        .where(
          (handed) =>
              handed.file.sheets.any((sheet) => names.contains(sheet.cut)),
        )
        .firstOrNull
        ?.file;
  }

  /// The cuts of [groups] — each a file of the export, its cuts by name —
  /// whose sheet has a tab of this name already.
  List<String> cutsThatHaveTheTab(Iterable<List<String>> groups) => [
    for (final cuts in groups)
      for (final (:cut, :tabs)
          in _fileOf(cuts)?.sheets ?? const <ReceivedTdtsSheet>[])
        if (cuts.any((name) => name.trim() == cut) &&
            tabs.contains(tab.isEmpty ? cut : tab))
          cut,
  ];

  /// [timeSheets] of ours, called [tab] (`tdtsSheetsCalled`), in the file
  /// that holds one of their cuts ([ReceivedTdts.withTabs]), or null where
  /// none does.
  String? contentWith(List<Map<String, dynamic>> timeSheets) =>
      _fileOf([
        for (final sheet in timeSheets) '${(sheet['header'] as Map)['cut']}',
      ])?.withTabs(
        timeSheets,
        replaced: replaces,
        // It keeps its own name; ours is bumped as a second file of one
        // name is.
        claimed: (name, taken) => claimedOutputName(
          name,
          {...taken},
          keyOf: (name) => name,
          isFolder: true,
        ),
      );

  /// [path] — or the first name beside it that is none of the [files]: one
  /// handed over is never written over.
  String besideThem(String path) {
    String spelled(String path) => path.replaceAll(r'\', '/').toLowerCase();
    final folder = File(path).parent.path;
    final at = path.length - File(path).uri.pathSegments.last.length;
    final name = claimedOutputName(
      path.substring(at),
      {for (final (path: handed, file: _) in files) spelled(handed)},
      keyOf: (name) => spelled('$folder/$name'),
    );
    return '${path.substring(0, at)}$name';
  }
}

/// Asks for the TDTS files an export puts its timesheets into as the tab
/// called [tab], and, where the sheet of one of [groups]' cuts has a tab of
/// that name, whether ours replaces it or stands beside it. Null where the
/// person backed out, or picked what is no TDTS — which is said.
///
/// 🗣️I-231-Q1 (유저 2026-12-20) 「받은 TDTS 에 새 탭으로 더하기」: the file
/// is picked at each export, and 「같은 이름의 탭이 있으면 바꿀지 새로 더할지
/// 묻는다」.
Future<TdtsHandedOver?> askTdtsHandedOver(
  BuildContext context, {
  required String tab,
  required List<List<String>> groups,
  String? initialDirectory,
}) async {
  final picked = await pickFileGrantsForUser(
    context,
    supportedExtensions: const ['tdts'],
    allowMultiple: true,
    acceptsDocuments: true,
    initialDirectory: initialDirectory,
  );
  final files = <({String path, ReceivedTdts file})>[];
  final unread = <String>[];
  for (final grant in picked) {
    final path = grant.document?.uri ?? grant.path!;
    switch (ReceivedTdts.read(await _textOf(grant))) {
      case final file?:
        files.add((path: path, file: file));
      case null:
        unread.add(grant.document?.name ?? File(path).uri.pathSegments.last);
    }
  }
  if (!context.mounted || picked.isEmpty) {
    return null;
  }
  final strings = AppText.strings;
  if (unread.isNotEmpty) {
    await showAppNotice(
      context,
      title: strings.exTimesheetFormat,
      message: [for (final name in unread) strings.imUnreadable(name)]
          .join('\n'),
    );
    return null;
  }
  TdtsHandedOver answered({required bool replaces}) =>
      TdtsHandedOver(files: files, tab: tab, replaces: replaces);
  final taken = answered(replaces: false).cutsThatHaveTheTab(groups);
  if (taken.isEmpty) {
    return answered(replaces: false);
  }
  final another = await askConfirm(
    context,
    ConfirmQuestion(
      keys: confirmDialogKeys('tdts-tab-taken'),
      title: strings.exTabTakenTitle,
      message: strings.exTabTakenBody(tab.isEmpty ? taken.first : tab),
      details: [NoticeDetails(taken, heading: strings.exCut, open: true)],
    ),
    accept: ConfirmChoice(strings.exTabAddAnother),
    decline: ConfirmChoice(strings.commonReplace),
  );
  return another == null ? null : answered(replaces: !another);
}

/// What the file of [grant] holds as text — nothing where it does not read.
/// A document with no path of its own is read off a copy (PICK-7).
Future<String> _textOf(FolderGrant grant) async {
  final copy = switch (grant.document) {
    final document? => ProviderDocuments.copyIn(document.uri),
    null => null,
  };
  try {
    await copy?.done;
    return await File(copy?.destination ?? grant.path!).readAsString();
  } on Object {
    return '';
  } finally {
    if (copy != null) {
      ProviderDocuments.letGo(copy.destination);
    }
  }
}
