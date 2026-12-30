import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/effects_by_row.dart';
import '../../models/layer_effect.dart';
import '../../services/persistence/anicel_file_service.dart';
import '../../services/persistence/file_type_groups.dart';
import '../../services/persistence/folder_grant.dart';
import '../../services/persistence/provider_documents.dart';
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart';
import '../widgets/app_window.dart';
import '../widgets/content_scrollbar.dart';
import '../widgets/glyph_text_button.dart';
import 'app_confirm_dialog.dart' show showAppNotice;
import 'behind_the_wait_window.dart';
import 'folder_pick_flow.dart' show pickProjectGrantForUser;

/// Asks for a project's file and for one of its rows, and answers with that
/// row — null where the person backed out, or where there is none to choose,
/// which is said. Of one whose effects it [takes] none of, the row is dim.
///
/// 🗣️the-fx-system-grows-with-its-users-Q5 (유저 2026-12-29) = B: 「프로젝트
/// 파일을 열지 않고 그 안의 레이어를 골라 이펙트만 가져온다」 — so its
/// document alone is read (`AnicelFileService.projectIn`): none of its cels
/// or its media, and no tab of it opens.
Future<RowOfEffects?> askForARowOfAnotherProject(
  BuildContext context, {
  required bool Function(List<LayerEffect> effects) takes,
}) async {
  final grant = await pickProjectGrantForUser(
    context,
    supportedExtensions: FileTypeGroups.anicelProject.extensions ?? const [],
  );
  if (grant == null || !context.mounted) {
    return null;
  }
  final name = ProviderDocuments.nameOf(grant.document?.uri ?? grant.path!);
  final rows = await bringBehindTheWaitWindow(context, () => _rowsIn(grant));
  if (!context.mounted) {
    return null;
  }
  if (rows == null || rows.isEmpty) {
    await showAppNotice(
      context,
      title: AppText.strings.commonNotice,
      message: rows == null
          ? AppText.strings.imUnreadable(name)
          : AppText.strings.projectHasNoEffects(name),
    );
    return null;
  }
  return showDialog<RowOfEffects>(
    context: context,
    builder: (context) =>
        EffectsOfAProjectWindow(project: name, rows: rows, takes: takes),
  );
}

/// The rows with effects in the project of [grant] — null where it does not
/// read. It comes as one that is opened does, off a cloud or a copy of a
/// document with no path of its own.
Future<List<RowOfEffects>?> _rowsIn(FolderGrant grant) async {
  try {
    final file = await FolderPicker.materializeOpenedFile(
      grant.document?.uri ?? grant.path!,
    );
    try {
      return effectsByRow(await const AnicelFileService().projectIn(file.path));
    } finally {
      ProviderDocuments.letGo(file.path);
      await FolderPicker.letGoOfStagedCopy(file);
    }
  } on Object {
    return null;
  }
}

/// The rows of a project that have effects, one to be chosen by a press on
/// it.
class EffectsOfAProjectWindow extends StatelessWidget {
  const EffectsOfAProjectWindow({
    super.key,
    required this.project,
    required this.rows,
    required this.takes,
  });

  /// What its file is called.
  final String project;
  final List<RowOfEffects> rows;

  /// Whether what they are chosen for takes any of a row's.
  final bool Function(List<LayerEffect> effects) takes;

  static const double _rowHeight = 40;

  @override
  Widget build(BuildContext context) => AppWindow(
    windowKey: const ValueKey<String>('effects-of-a-project-window'),
    title: project,
    titleIcon: Icons.auto_awesome_motion_outlined,
    onClose: () => Navigator.of(context).pop(),
    width: 560,
    scrollBody: false,
    body: SizedBox(
      height: _rowHeight * 10,
      child: ContentScrollbar(
        builder: (context, controller) => ListView.builder(
          controller: controller,
          itemExtent: _rowHeight,
          itemCount: rows.length,
          itemBuilder: (context, index) => GlyphTextButton(
            keyValue: 'effects-of-a-project-$index',
            glyph: Icons.auto_awesome_outlined,
            label: _wordsOf(rows[index]),
            onPressed: takes(rows[index].effects)
                ? () => Navigator.of(context).pop(rows[index])
                : null,
          ),
        ),
      ),
    ),
  );

  static String _wordsOf(RowOfEffects row) {
    final place = [?row.cut, row.row].join(' / ');
    return '$place — ${effectNames(row.effects, AppText.language)}';
  }
}
