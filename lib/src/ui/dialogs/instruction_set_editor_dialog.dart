import '../widgets/app_icon_button.dart';
import 'package:flutter/material.dart';

import '../../models/camera_instruction.dart';
import '../timeline/instruction_icon_palette.dart';
import '../theme/app_theme.dart' show AppColors, AppCursors, AppShapes;
import '../widgets/app_window.dart';
import 'app_prompt_dialog.dart';
import 'dialog_verb.dart';
import '../text/app_strings.dart';
import '../input/control_press_claim.dart';

/// Edits the project's instruction vocabulary: rename defs, repick their
/// icons, add custom ones, delete. Pops the edited [CameraInstructionSet]
/// (or nothing on cancel); the caller commits it as one undo step.
///
/// Deleting a def leaves events referencing it dangling by design — they
/// render with the fallback glyph and the raw id, nothing breaks.
class InstructionSetEditorDialog extends StatefulWidget {
  const InstructionSetEditorDialog({super.key, required this.initialSet});

  final CameraInstructionSet initialSet;

  @override
  State<InstructionSetEditorDialog> createState() =>
      _InstructionSetEditorDialogState();
}

class _InstructionSetEditorDialogState
    extends State<InstructionSetEditorDialog> {
  late List<CameraInstructionDef> _defs = [...widget.initialSet.defs];

  String _nextCustomId() => CameraInstructionSet(defs: _defs).freeCustomId();

  Future<void> _editDef(int index) async {
    final edited = await _askDef(_defs[index]);
    if (edited == null || !mounted) {
      return;
    }
    setState(() => _defs = [..._defs]..[index] = edited);
  }

  // ↩️A new def handed back with an empty name was dropped here without a
  // word, its window gone with Save lit (card an-empty-direction-mark-name-
  // closes-the-window-with-save-lit) — and an edited one was kept nameless.
  // The name window refuses an empty name itself now.
  Future<void> _addDef() async {
    final created = await _askDef(
      CameraInstructionDef(id: _nextCustomId(), name: '', iconKey: 'note'),
    );
    if (created == null || !mounted) {
      return;
    }
    setState(() => _defs = [..._defs, created]);
  }

  /// [def] as its window leaves it, or null on cancel: its name asked as
  /// every name is ([AppPromptDialog] — trimmed, an empty one refused with
  /// a warning under the field and the window kept, Enter saving) and its
  /// looks picked under it ([_InstructionDefLooks]), saved together.
  Future<CameraInstructionDef?> _askDef(CameraInstructionDef def) async {
    final strings = AppText.strings;
    var looks = def;
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AppPromptDialog(
        windowKey: const ValueKey<String>('instruction-def-dialog'),
        fieldKey: const ValueKey<String>('instruction-def-name-field'),
        cancelKey: const ValueKey<String>('instruction-def-cancel-button'),
        confirmKey: const ValueKey<String>('instruction-def-save-button'),
        title: strings.instructionDefTitle,
        titleIcon: Icons.edit_outlined,
        fieldLabel: strings.instructionDefNameLabel,
        initialValue: def.name,
        confirmLabel: strings.commonSave,
        emptyError: strings.instructionDefNameEmpty,
        width: 400,
        extra: _InstructionDefLooks(
          def: def,
          onChanged: (picked) => looks = picked,
        ),
      ),
    );
    return name == null ? null : looks.copyWith(name: name);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    return AppWindow(
      windowKey: const ValueKey<String>('instruction-set-dialog'),
      title: strings.instructionsTitle,
      titleIcon: Icons.videocam_outlined,
      onClose: () => Navigator.of(context).pop(),
      width: 420,
      height: 520,
      scrollBody: false,
      body: SizedBox(
        width: 380,
        height: 420,
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                itemCount: _defs.length,
                itemBuilder: (context, index) {
                  final def = _defs[index];
                  return ListTile(
                    key: ValueKey<String>('instruction-def-row-${def.id}'),
                    dense: true,
                    leading: Icon(
                      instructionIconFor(def.iconKey),
                      size: 20,
                      color: def.colorValue == null
                          ? null
                          : Color(def.colorValue!),
                    ),
                    title: Text(def.name),
                    onTap: () => _editDef(index),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIconButton(
                          keyValue: 'instruction-def-edit-${def.id}',
                          tooltip: strings.instructionEditTooltip,
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => _editDef(index),
                        ),
                        AppIconButton(
                          keyValue: 'instruction-def-delete-${def.id}',
                          tooltip: strings.instructionDeleteTooltip,
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => setState(
                            () => _defs = [..._defs]..removeAt(index),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey<String>('instruction-def-add-button'),
                onPressed: _addDef,
                // 「＋가 있는 모든 곳, 공통적으로」 — the glyph only. The
                // label beside it stays the button's own colour, which is
                // what "＋라는 아이콘에만" means when there is a label.
                icon: Icon(
                  Icons.add,
                  size: 16,
                  color: AppColors.addGlyph(enabled: true),
                ),
                label: Text(strings.instructionAddButton),
              ),
            ),
          ],
        ),
      ),
      actions: saveActions(
        context,
        prefix: 'instruction-set',
        onSave: () =>
            Navigator.of(context).pop(CameraInstructionSet(defs: _defs)),
      ),
    );
  }
}

/// One def's looks under its name in its window ([_askDef]): an icon from
/// the curated palette, a chip tint and the span mark (duration line / FI /
/// FO / O.L) — the user pairs any of them with any name, which is the
/// customization point. Each pick is handed to [onChanged] as [def] wearing
/// all three.
class _InstructionDefLooks extends StatefulWidget {
  const _InstructionDefLooks({required this.def, required this.onChanged});

  final CameraInstructionDef def;
  final ValueChanged<CameraInstructionDef> onChanged;

  @override
  State<_InstructionDefLooks> createState() => _InstructionDefLooksState();
}

/// Preset chip tints (readable on the dark theme); null = the default
/// row text color.
const List<int> instructionColorPalette = [
  0xFFE57373, // red
  0xFFFFB74D, // orange
  0xFFFFF176, // yellow
  0xFF81C784, // green
  0xFF4DB6AC, // teal
  0xFF64B5F6, // blue
  0xFFBA68C8, // purple
  0xFFF06292, // pink
];

/// Display labels for the mark picker; the shapes themselves live in the
/// row/sheet painters.
const Map<CameraInstructionMarkType, String> _markLabels = {
  CameraInstructionMarkType.bar: 'A⊢─⊣B',
  CameraInstructionMarkType.fi: 'FI ▷',
  CameraInstructionMarkType.fo: '◁ FO',
  // F-192: the white screen is a choice a term makes, so a custom term can.
  CameraInstructionMarkType.wi: 'WI ▷',
  CameraInstructionMarkType.wo: '◁ WO',
  CameraInstructionMarkType.ol: 'O.L ⋈',
};

class _InstructionDefLooksState extends State<_InstructionDefLooks> {
  late String _iconKey = widget.def.iconKey;
  late int? _colorValue = widget.def.colorValue;
  late CameraInstructionMarkType _markType = widget.def.markType;

  /// [change] made, and the def wearing it handed on.
  void _pick(VoidCallback change) {
    setState(change);
    widget.onChanged(
      widget.def.copyWith(
        iconKey: _iconKey,
        colorValue: () => _colorValue,
        markType: _markType,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final strings = AppText.strings;
    // ⛔No scroller of its own: the window scrolls its body already (see
    // the timesheet info dialog for why — the bar's lane belongs outside).
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 2),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            strings.instructionEditorIcon,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final entry in instructionIconPalette.entries)
              ControlPressClaim(
                onPressed: () => _pick(() => _iconKey = entry.key),
                child: InkWell(
                  mouseCursor: AppCursors.press,
                  key: ValueKey<String>('instruction-icon-${entry.key}'),
                  onTap: silentPress(
                    () => _pick(() => _iconKey = entry.key),
                  ),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: ShapeDecoration(
                      shape: AppShapes.container(
                        AppShapes.windowRadius,
                        side: BorderSide(
                          color: _iconKey == entry.key
                              ? colorScheme.secondary
                              : colorScheme.outlineVariant,
                          width: _iconKey == entry.key ? 2 : 1,
                        ),
                      ),
                    ),
                    child: Icon(entry.value, size: 18),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            strings.instructionEditorColor,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            // Default = no tint: the chip uses the row text color.
            ControlPressClaim(
              onPressed: () => _pick(() => _colorValue = null),
              child: InkWell(
                mouseCursor: AppCursors.press,
                key: const ValueKey<String>('instruction-color-default'),
                onTap: silentPress(
                  () => _pick(() => _colorValue = null),
                ),
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: ShapeDecoration(
                    shape: CircleBorder(
                      side: BorderSide(
                        color: _colorValue == null
                            ? colorScheme.secondary
                            : colorScheme.outlineVariant,
                        width: _colorValue == null ? 2 : 1,
                      ),
                    ),
                  ),
                  child: Icon(
                    Icons.format_color_reset_outlined,
                    size: 14,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            for (final color in instructionColorPalette)
              ControlPressClaim(
                onPressed: () => _pick(() => _colorValue = color),
                child: InkWell(
                  mouseCursor: AppCursors.press,
                  key: ValueKey<String>(
                    'instruction-color-${color.toRadixString(16)}',
                  ),
                  onTap: silentPress(
                    () => _pick(() => _colorValue = color),
                  ),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: ShapeDecoration(
                      color: Color(color),
                      shape: CircleBorder(
                        side: BorderSide(
                          color: _colorValue == color
                              ? colorScheme.secondary
                              : colorScheme.outlineVariant,
                          width: _colorValue == color ? 2 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            strings.instructionEditorMark,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ),
        const SizedBox(height: 4),
        // How this term's spans draw on rows and the printed sheet:
        // straight duration line, FI/FO fade wedge or O.L bowtie.
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final entry in _markLabels.entries)
              ControlPressClaim(
                onPressed: () => _pick(() => _markType = entry.key),
                child: InkWell(
                  mouseCursor: AppCursors.press,
                  key: ValueKey<String>(
                    'instruction-mark-${entry.key.jsonValue}',
                  ),
                  onTap: silentPress(
                    () => _pick(() => _markType = entry.key),
                  ),
                  child: Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: ShapeDecoration(
                      shape: AppShapes.container(
                        AppShapes.windowRadius,
                        side: BorderSide(
                          color: _markType == entry.key
                              ? colorScheme.secondary
                              : colorScheme.outlineVariant,
                          width: _markType == entry.key ? 2 : 1,
                        ),
                      ),
                    ),
                    child: Center(
                      child: Text(
                        entry.value,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
