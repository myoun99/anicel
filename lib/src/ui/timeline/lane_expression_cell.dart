import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/inline_edit_field.dart';
import '../widgets/rail_glyph_button.dart' show RailPlateButton;
import 'property_lane_model.dart' show LaneSaid;

/// THE TEXT OF WHAT A LANE GOES BY, typed where it stands, and what is wrong
/// with it under it.
///
/// 🗣️유저 2026-12-29 「A 전부.」, of the mock: 「식이 틀리면 무엇이 틀렸는지
/// 그 자리에 나옵니다」. The line it says that in is there with nothing wrong
/// too.
class LaneExpressionCell extends StatefulWidget {
  const LaneExpressionCell({
    super.key,
    required this.name,
    required this.said,
    required this.onSubmit,
  });

  /// What a finder calls the text — and, with `-field` after it, what it is
  /// typed in.
  final String name;
  final LaneSaid said;

  /// Null leaves it read-only.
  final ValueChanged<String>? onSubmit;

  @override
  State<LaneExpressionCell> createState() => _LaneExpressionCellState();
}

class _LaneExpressionCellState extends State<LaneExpressionCell> {
  bool _typing = false;

  static const TextStyle _type = TextStyle(fontSize: 12, height: 1.3);
  static const EdgeInsets _inset = EdgeInsets.symmetric(
    horizontal: 6,
    vertical: 4,
  );

  void _stop() => setState(() => _typing = false);

  @override
  Widget build(BuildContext context) {
    final (:text, :fault) = widget.said;
    final onSubmit = widget.onSubmit;
    final box = AppShapes.container(AppShapes.wellRadius);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: DecoratedBox(
            decoration: ShapeDecoration(color: AppColors.backdrop, shape: box),
            child: _typing
                ? Padding(
                    padding: _inset,
                    child: InlineEditField.name(
                      fieldKey: ValueKey<String>('${widget.name}-field'),
                      initialText: text,
                      selectsAll: false,
                      maxLines: null,
                      textStyle: _type,
                      onCancel: _stop,
                      onSubmit: (typed) {
                        _stop();
                        onSubmit!(typed);
                      },
                    ),
                  )
                : RailPlateButton(
                    name: widget.name,
                    tooltip: '',
                    semanticLabel: text,
                    shape: box,
                    onPressed: onSubmit == null
                        ? null
                        : () => setState(() => _typing = true),
                    child: Padding(
                      padding: _inset,
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: EllipsisText(text, maxLines: 2, style: _type),
                      ),
                    ),
                  ),
          ),
        ),
        SizedBox(
          height: 18,
          child: Align(
            alignment: Alignment.centerLeft,
            child: EllipsisText(
              fault ?? '',
              maxLines: 1,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
