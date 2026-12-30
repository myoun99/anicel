import 'package:flutter/material.dart';

import 'ellipsis_text.dart';

/// One line of small words in the quiet ink, said beside or under what they
/// are about: what a preset holds, where a point stands, what a rule is
/// called.
EllipsisText quietLine(
  BuildContext context,
  String text, {
  Key? key,
  double? fontSize,
}) {
  final theme = Theme.of(context);
  return EllipsisText(
    text,
    key: key,
    maxLines: 1,
    style: theme.textTheme.labelSmall?.copyWith(
      fontSize: fontSize,
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );
}
