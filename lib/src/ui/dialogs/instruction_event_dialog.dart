import 'package:flutter/material.dart';

import '../../models/camera_instruction.dart';
import '../../models/exposure_instruction.dart';
import '../timeline/instruction_icon_palette.dart';
import 'instance_edit_dialog.dart';
import 'instance_edit_preview.dart';
import '../widgets/app_window.dart';
import '../widgets/panel_flyout.dart';
import '../widgets/pill_strip.dart';
import '../text/app_strings.dart';

/// What the instruction event dialog resolved to: an event to apply, a
/// deletion, or (when the user edited the vocabulary meanwhile) the edited
/// instruction set rides along so the caller commits both.
class InstructionEventDialogResult {
  const InstructionEventDialogResult({
    this.instructionId,
    this.text,
    this.valueA,
    this.valueB,
    this.strength,
    this.delete = false,
  });

  final String? instructionId;

  /// Free per-event text (independent of the mark); empty → vocabulary
  /// name fallback.
  final String? text;
  final String? valueA;
  final String? valueB;

  /// The strength picked, on a term that takes one
  /// ([instructionTermsWithStrength]); null on every other.
  final InstructionStrength? strength;
  final bool delete;
}

/// The instruction layer's instance editor in the shared shell: the sheet's
/// start/end instance names (A/B), the mark (vocabulary pick — the def
/// carries bar/O.L), the free instruction name and the live paper-block
/// preview. ↩️A memo field fed the line a new span wrote into the
/// timesheet's memo band; that behaviour went, remnants and all (I-72). New events are created ONE frame long like
/// drawing cels — the grips own the length afterwards (the R3 length input
/// is retired). Blank fields simply don't display. Editing an existing
/// event offers Delete.
class InstructionEventDialog extends StatefulWidget {
  const InstructionEventDialog({
    super.key,
    required this.instructionSet,
    this.initialInstructionId,
    this.initialText,
    this.initialValueA,
    this.initialValueB,
    this.initialStrength,
    this.editing = false,
    this.onEditInstructionSet,
    this.previewAxis = Axis.horizontal,
    this.namedByItsCuts,
    this.offersNoMark = false,
  });

  /// Whether the mark picker offers 「(없음)」 — a span with no mark
  /// ([InstructionEvent.instructionId] null), on a row whose block stands
  /// without one (I-72-block-without-instruction, 유저 2026-10-08:
  /// 「지시 기호 없는상태 존재하도록. (없음) 이런식?」). A null
  /// [initialInstructionId] then opens on it; without it, on the
  /// vocabulary's first entry.
  final bool offersNoMark;

  /// A span whose writing is not the user's: this names a draft the way its
  /// row shows it — a transition's, whose targets are certain (F-229, 유저:
  /// 「트랜지션 레이어는 대상이 확실해서 시작이름 끝이름 기호이름 이런거 정할
  /// 필요가 없으니 이쪽에서 등록」). Non-null leaves the name and end-name
  /// fields out, previews the derived writing, and hands none of it back.
  final InstructionEvent Function(InstructionEvent draft)? namedByItsCuts;

  final CameraInstructionSet instructionSet;
  final String? initialInstructionId;
  final String? initialText;
  final String? initialValueA;
  final String? initialValueB;
  final InstructionStrength? initialStrength;

  /// Whether an existing event is being edited (shows Delete).
  final bool editing;

  /// Opens the vocabulary editor; the host owns the flow so the edited set
  /// commits through the session even when this dialog is cancelled.
  final VoidCallback? onEditInstructionSet;

  /// Follows the timeline orientation so the preview matches what the
  /// user is looking at.
  final Axis previewAxis;

  @override
  State<InstructionEventDialog> createState() => _InstructionEventDialogState();
}

class _InstructionEventDialogState extends State<InstructionEventDialog> {
  late String? _instructionId = widget.offersNoMark
      ? widget.initialInstructionId
      : widget.initialInstructionId ??
            widget.instructionSet.defs.firstOrNull?.id;

  late InstructionStrength? _strength = widget.initialStrength;

  /// Whether the mark picked takes a strength — the field stands either
  /// way, live only then.
  bool get _takesStrength =>
      instructionTermsWithStrength.contains(_instructionId);

  /// The strength as the fields stand: none on a mark that takes none.
  InstructionStrength? get _strengthNow => _takesStrength ? _strength : null;

  /// Whether the fields as they stand make a span — one with no mark only
  /// where the picker offers none.
  bool get _canSubmit => _instructionId != null || widget.offersNoMark;
  late final TextEditingController _textController = TextEditingController(
    text: widget.initialText ?? '',
  );
  late final TextEditingController _valueAController = TextEditingController(
    text: widget.initialValueA ?? '',
  );
  late final TextEditingController _valueBController = TextEditingController(
    text: widget.initialValueB ?? '',
  );

  @override
  void initState() {
    super.initState();
    // Live preview: repaint on every keystroke.
    _textController.addListener(_onFieldsChanged);
    _valueAController.addListener(_onFieldsChanged);
    _valueBController.addListener(_onFieldsChanged);
  }

  void _onFieldsChanged() => setState(() {});

  @override
  void dispose() {
    _textController.dispose();
    _valueAController.dispose();
    _valueBController.dispose();
    super.dispose();
  }

  String? _trimmedOrNull(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? null : text;
  }

  /// The primary button's — and so Enter's in any of the written fields
  /// ([AppWindowAction.enters]), off while the button is.
  void _submit() {
    final written = widget.namedByItsCuts == null;
    Navigator.of(context).pop(
      InstructionEventDialogResult(
        instructionId: _instructionId,
        text: written ? _trimmedOrNull(_textController) : null,
        valueA: written ? _trimmedOrNull(_valueAController) : null,
        valueB: written ? _trimmedOrNull(_valueBController) : null,
        strength: _strengthNow,
      ),
    );
  }

  /// The event as the fields stand, for the preview — named the way its row
  /// shows it when the writing is not the user's.
  InstructionEvent _draft(String? instructionId) {
    final draft = InstructionEvent(
      instructionId: instructionId,
      length: InstanceEditPreview.maxKoma,
      text: _trimmedOrNull(_textController),
      valueA: _trimmedOrNull(_valueAController),
      valueB: _trimmedOrNull(_valueBController),
      strength: _strengthNow,
    );
    return widget.namedByItsCuts?.call(draft) ?? draft;
  }

  @override
  Widget build(BuildContext context) {
    final instructionId = _instructionId;
    final picked = widget.instructionSet.defs
        .where((def) => def.id == instructionId)
        .firstOrNull;
    final strings = AppText.strings;
    return InstanceEditDialogShell(
      title: widget.editing
          ? strings.instructionEventEditTitle
          : strings.instructionEventAddTitle,
      titleIcon: Icons.videocam_outlined,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppWindowField(
            label: strings.instructionMarkLabel,
            emphasized: true,
            child: PanelFlyoutButton(
              key: const ValueKey<String>('instruction-def-dropdown'),
              label:
                  picked?.name ??
                  (widget.offersNoMark && instructionId == null
                      ? strings.instructionMarkNone
                      : ''),
              icon: picked == null ? null : instructionIconFor(picked.iconKey),
              expand: true,
              entriesBuilder: () => [
                if (widget.offersNoMark)
                  PanelFlyoutItem(
                    keyValue: 'instruction-option-none',
                    label: strings.instructionMarkNone,
                    selected: instructionId == null,
                    onSelected: () => setState(() => _instructionId = null),
                  ),
                ...widget.instructionSet.defs.asFlyoutValueChoices(
                  current: picked,
                  choiceOf: (def) => PanelFlyoutChoice(
                    key: 'instruction-option-${def.id}',
                    label: def.name,
                    icon: instructionIconFor(def.iconKey),
                  ),
                  onPicked: (def) => setState(() => _instructionId = def.id),
                ),
              ],
            ),
          ),
          // 🗣️I-225 (유저 2026-12-14): 「지시 정하면 해당하는 지시는 세기
          // 항목 생겨서 약/중/강 고를수있게」 — its place always kept, live
          // on the terms that take one (-Q2: the effects).
          const SizedBox(height: 12),
          AppWindowField(
            label: strings.instructionStrengthLabel,
            child: PillStrip.even(
              items: [
                for (final (key, label, strength) in [
                  ('none', strings.commonNone, null),
                  ('weak', strings.instructionStrengthWeak,
                      InstructionStrength.weak),
                  ('medium', strings.instructionStrengthMedium,
                      InstructionStrength.medium),
                  ('strong', strings.instructionStrengthStrong,
                      InstructionStrength.strong),
                ])
                  PillItem(
                    keyValue: 'instruction-strength-$key',
                    label: label,
                    selected: _takesStrength && _strength == strength,
                    onTap: _takesStrength
                        ? () => setState(() => _strength = strength)
                        : null,
                  ),
              ],
            ),
          ),
          if (widget.namedByItsCuts == null) ...[
            const SizedBox(height: 12),
            AppWindowTextField(
              label: strings.instructionNameLabel,
              fieldKey: const ValueKey<String>('instruction-text-field'),
              controller: _textController,
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: AppWindowTextField(
                    label: strings.instructionStartLabel,
                    fieldKey:
                        const ValueKey<String>('instruction-value-a-field'),
                    controller: _valueAController,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: AppWindowTextField(
                    label: strings.instructionEndLabel,
                    fieldKey:
                        const ValueKey<String>('instruction-value-b-field'),
                    controller: _valueBController,
                  ),
                ),
              ],
            ),
          ],
          if (widget.onEditInstructionSet != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey<String>('instruction-edit-set-button'),
                onPressed: widget.onEditInstructionSet,
                icon: const Icon(Icons.tune, size: 16),
                label: Text(strings.instructionEditSetButton),
              ),
            ),
          ],
        ],
      ),
      preview: _canSubmit
          ? InstanceEditPreview.instruction(
              axis: widget.previewAxis,
              event: _draft(instructionId),
              defById: widget.instructionSet.defById,
            )
          : null,
      onSubmit: _canSubmit ? _submit : null,
      onDelete: widget.editing
          ? () => Navigator.of(
              context,
            ).pop(const InstructionEventDialogResult(delete: true))
          : null,
    );
  }
}
