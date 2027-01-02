import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/brush/selection_shape_history_command.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/lit_band.dart';

/// Two small laws with nothing naming them (the audit's untested-file
/// pass, 2026-09-05): the grips' colour ladder, and selecting as an
/// undoable step.
void main() {
  group('the grip ladder', () {
    test('nothing at rest, the hover under a pointer, the accent while a '
        'hand drags it — 🚨the drag wins over the pointer, which is always '
        'still over it — and each is told once', () {
      final light = GripLight();
      addTearDown(light.dispose);
      final told = <Color?>[];
      light.addListener(() => told.add(light.ink));
      expect(light.ink, isNull);
      light
        ..hovered = true
        ..hovered = true
        ..dragging = true
        ..dragging = true
        ..dragging = false
        ..hovered = false;
      expect(told, [
        AppColors.gripHover,
        AppColors.accent,
        AppColors.gripHover,
        null,
      ]);
    });
  });

  group('selecting is an action like any other', () {
    /// The selection channel, standing in for the app's.
    CanvasSelectionCommands channel() => CanvasSelectionCommands();

    CanvasSelectionRegion region(double left) => CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(
        left: left,
        top: 0,
        right: left + 10,
        bottom: 10,
      ),
    );

    test('execute puts the region on the channel, undo puts the old one '
        'back', () {
      final commands = channel();
      final before = region(0);
      final after = region(50);
      commands.applyRegion(before);

      final command = SelectionShapeHistoryCommand(
        channel: commands,
        before: before,
        after: after,
      );

      command.execute();
      expect(commands.region?.selectedBounds.left, 50);

      command.undo();
      expect(commands.region?.selectedBounds.left, 0);
    });

    test('🚨undoing a DESELECT puts the ants back — the region is app '
        'state, so it restores whether or not a selection layer is '
        'mounted', () {
      final commands = channel();
      final before = region(0);
      commands.applyRegion(before);

      final command = SelectionShapeHistoryCommand(
        channel: commands,
        before: before,
        after: null,
      );

      command.execute();
      expect(commands.region, isNull);

      command.undo();
      expect(commands.region?.selectedBounds.left, 0);
    });

    test('the description says which of the two it was', () {
      final commands = channel();
      expect(
        SelectionShapeHistoryCommand(
          channel: commands,
          before: region(0),
          after: null,
        ).description,
        'Deselect',
      );
      expect(
        SelectionShapeHistoryCommand(
          channel: commands,
          before: null,
          after: region(0),
        ).description,
        'Select',
      );
    });
  });
}
