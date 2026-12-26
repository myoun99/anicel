import 'package:flutter/material.dart';

import '../input/control_press_claim.dart';
import '../widgets/app_icon_button.dart';
import 'canvas_capsule.dart';

/// What the canvas could not show, said in [words] on a pill of its own
/// ([CanvasBarPill], the transform box's look), [onOpen] opening the window
/// that says the rest: the pictures that would not read
/// (`UnreadPicturesPill`), a frame the graphics device refused
/// (`RefusedFrameWarning`).
class CanvasWarningPill extends StatelessWidget {
  const CanvasWarningPill({
    super.key,
    required this.name,
    required this.words,
    required this.onOpen,
  });

  /// What the pill, its button and its words are keyed by.
  final String name;
  final String words;
  final VoidCallback onOpen;

  // A press on its rim is the pill's too, as the verbs' pills have it
  // (`CanvasTargetPill`).
  @override
  Widget build(BuildContext context) => ControlPressClaim(
    onPressed: null,
    child: CanvasBarPill(
      keyValue: name,
      children: [
        AppIconButton(
          keyValue: '$name-list',
          tooltip: words,
          icon: const Icon(Icons.error_outline),
          onPressed: onOpen,
        ),
        ControlPressClaim(
          onPressed: onOpen,
          child: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Text(
              words,
              key: ValueKey<String>('$name-words'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ),
      ],
    ),
  );
}
