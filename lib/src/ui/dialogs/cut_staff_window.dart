import 'package:flutter/material.dart';

import '../../models/cut_metadata.dart';
import '../../models/layer_mark.dart';
import '../../models/layer_process.dart';
import '../shortcuts/editor_action_icons.dart' show editorActionIcon;
import '../shortcuts/editor_action_registry.dart';
import '../shortcuts/editor_shortcut_scope.dart';
import '../widgets/app_window.dart';
import 'dialog_verb.dart';
import 'staff_process_folds.dart';

/// What 컷 스태프's 저장 gives: the stages whose [names] were changed — every
/// other stage keeps each cut's own — and the folds it was saved with
/// ([openFolds], F-291-Q4 「파일에, 저장 버튼을 누를 때만」).
typedef CutStaffSave = ({
  Map<LayerMark, String> names,
  Set<LayerProcess> openFolds,
});

/// 컷 스태프 — who does each stage's work on the cuts it is about: a name per
/// colour label a cut keeps — every stage but the conte's, the work's
/// (유저 2026-10-08, F-291-Q1: 「원화 작업자나 시아게는 컷마다 다름 …
/// 나머진 컷마다 스태프설정」). ↩️It was 「컷 설정」 until 2026-12-20 (유저:
/// 「컷 설정이 아니라 스태프 버튼이니까 이름 제대로 변경」). Opens on [cut]'s
/// names and folds; pops a [CutStaffSave], or null when cancelled.
class CutStaffWindow extends StatefulWidget {
  const CutStaffWindow({super.key, required this.cut, this.used = const []});

  /// The first addressed cut's: its own names, by label slug
  /// (`CutMetadata.staff`), and the folds it was last saved with.
  final CutMetadata cut;

  /// The staff written in the project so far ([StaffProcessFolds.used]).
  final List<String> used;

  @override
  State<CutStaffWindow> createState() => _CutStaffWindowState();
}

class _CutStaffWindowState extends State<CutStaffWindow> {
  late final Map<LayerMark, TextEditingController> _staff = staffFieldsOf(
    widget.cut.staffNameFor,
    holder: StaffHolder.cut,
  );

  late Set<LayerProcess> _open = widget.cut.openStaffFolds;

  @override
  void dispose() {
    for (final field in _staff.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop<CutStaffSave>((
      names: {
        for (final MapEntry(key: mark, value: field) in _staff.entries)
          if (field.text.trim() != widget.cut.staffNameFor(mark))
            mark: field.text.trim(),
      },
      openFolds: _open,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AppWindow(
      windowKey: const ValueKey<String>('cut-staff-window'),
      title: editorActionLabel(EditorActionIds.cutStaff),
      titleIcon: editorActionIcon(EditorActionIds.cutStaff),
      onClose: () => Navigator.of(context).pop(),
      width: 460,
      // ⛔No scroller of its own: `AppWindow` scrolls its body.
      body: SizedBox(
        width: 400,
        child: StaffProcessFolds(
          fields: _staff,
          keyPrefix: 'cut-staff',
          used: widget.used,
          open: widget.cut.openStaffFolds,
          onOpenChanged: (open) => _open = open,
        ),
      ),
      actions: saveActions(context, prefix: 'cut-staff', onSave: _submit),
    );
  }
}
