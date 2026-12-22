import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/paint_tool_state_notifier.dart';
import 'package:anicel/src/ui/brush/temporary_tool.dart';
import 'package:anicel/src/ui/brush/tool_press.dart';
import 'package:anicel/src/ui/brush/transform_tool_options.dart';

/// 🗣️F-615-Q2 (유저 2026-11-19, 「착지하고 나서 바꾼다」): with a range
/// moved in the box and not confirmed, a press that brings another tool
/// lands the box first and brings the tool once it has — every tool's
/// entrance through the notifier's one door ([PaintToolStateNotifier.bring]).
void main() {
  PaintToolStateNotifier toolsOn(
    _Door door, {
    CanvasTool tool = CanvasTool.move,
  }) => PaintToolStateNotifier(
    BrushToolState.defaults.copyWith(tool: tool),
    landsFirst: door.land,
  );

  test('a press for another tool waits for the landing, and brings its tool '
      'once it is done', () {
    final door = _Door();
    final tools = toolsOn(door);
    var pressed = 0;

    tools.bring(CanvasTool.eraser, () {
      pressed += 1;
      tools.value = tools.value.copyWith(tool: CanvasTool.eraser);
    });
    expect(door.waiting, hasLength(1), reason: 'it asked the door');
    expect((pressed, tools.value.tool), (0, CanvasTool.move));

    door.open();
    expect((pressed, tools.value.tool), (1, CanvasTool.eraser));
  });

  test('a press for the tool in hand runs at once — the door is not asked',
      () {
    final door = _Door();
    final tools = toolsOn(door);
    var pressed = 0;

    tools.bring(CanvasTool.move, () => pressed += 1);
    expect(door.waiting, isEmpty);
    expect(pressed, 1);
  });

  test('with no door, a press runs at once', () {
    final tools = PaintToolStateNotifier(BrushToolState.defaults);
    tools.bring(
      CanvasTool.eraser,
      () => tools.value = tools.value.copyWith(tool: CanvasTool.eraser),
    );
    expect(tools.value.tool, CanvasTool.eraser);
  });

  test('a press pressed while one waits takes its place', () {
    final door = _Door();
    final tools = toolsOn(door);
    final ran = <String>[];

    tools.bring(CanvasTool.eraser, () {
      ran.add('first');
      tools.value = tools.value.copyWith(tool: CanvasTool.eraser);
    });
    tools.bring(CanvasTool.brush, () {
      ran.add('last');
      tools.value = tools.value.copyWith(tool: CanvasTool.brush);
    });
    expect(door.waiting, hasLength(1), reason: 'one landing for the two');
    expect(tools.pressed, CanvasTool.brush);

    door.open();
    expect(ran, ['last']);
    expect(tools.value.tool, CanvasTool.brush);

    tools.bring(CanvasTool.eraser, () => ran.add('next'));
    expect(
      door.waiting,
      hasLength(1),
      reason: 'with nothing waiting, the next press asks the door again',
    );
  });

  /// 🗣️a-lone-alt-tap-leaves-the-held-range-deaf-Q1 (유저 2026-12-11):
  /// 「누르는 동안만 바뀌는 도구는 내려놓기가 아니다」.
  group('🗣️a hold puts nothing down', () {
    TemporaryTool holdOn(PaintToolStateNotifier tools) =>
        TemporaryTool.over(tools, memory: ToolHoldMemory());

    test('🚨held and let go, it asks the door nothing: the tool comes and '
        'goes at once', () {
      final door = _Door();
      final tools = toolsOn(door);
      final held = holdOn(tools)..hold(CanvasTool.eyedropper);
      expect(tools.value.tool, CanvasTool.eyedropper);
      held.release(keep: false);
      expect(tools.value.tool, CanvasTool.move);
      expect(door.waiting, isEmpty);
    });

    test('let go with its tool KEPT, it is that tool picked: the door is '
        'asked then, and the tool comes once it opens', () {
      final door = _Door();
      final tools = toolsOn(door);
      final held = holdOn(tools)..hold(CanvasTool.eraser);
      expect(door.waiting, isEmpty);

      held.release(keep: true);
      expect(door.waiting, hasLength(1));
      expect(
        tools.value.tool,
        CanvasTool.move,
        reason: 'whose box it is, till it has landed',
      );
      door.open();
      expect(tools.value.tool, CanvasTool.eraser);
    });

    test('🚨held while a brush picked waits for its landing, it follows that '
        'brush — and gives it back as it was picked, not the one before '
        'it', () {
      for (final letGoFirst in [false, true]) {
        final door = _Door();
        final tools = toolsOn(door);
        tools.bring(
          CanvasTool.brush,
          () => tools.holdBrush(
            tools.value.copyWith(tool: CanvasTool.brush, size: 77),
          ),
        );
        final held = holdOn(tools)..hold(CanvasTool.eyedropper);
        expect(tools.value.tool, CanvasTool.move, reason: 'all waits');
        if (letGoFirst) {
          held.release(keep: false);
          door.open();
        } else {
          door.open();
          expect(tools.value.tool, CanvasTool.eyedropper);
          held.release(keep: false);
        }
        expect(
          (tools.value.tool, tools.value.size),
          (CanvasTool.brush, 77),
          reason: 'let go first: $letGoFirst',
        );
      }
    });
  });

  test('a tool is taken up on the state in hand when it comes: a colour '
      'picked while it waits stays', () {
    final door = _Door();
    final tools = toolsOn(door);

    tools.bringTool(CanvasTool.eyedropper);
    tools.value = tools.value.copyWith(color: 0xFF123456);
    expect(tools.value.tool, CanvasTool.move);

    door.open();
    expect((tools.value.tool, tools.value.color), (
      CanvasTool.eyedropper,
      0xFF123456,
    ));
  });

  group('the rail, a tile and a tool key — pressTool', () {
    test('a tool of another group comes once the landing is done', () {
      final door = _Door();
      final tools = toolsOn(door);
      final transform = ValueNotifier(TransformToolOptions.defaults);

      pressTool(
        const RailToolPress(CanvasTool.brush),
        tool: tools,
        transform: transform,
      );
      expect(tools.value.tool, CanvasTool.move);

      door.open();
      expect(tools.value.tool, CanvasTool.brush);
    });

    test('a transform mode with the transform tool in hand is a setting of '
        'the open box: it lands nothing, at once', () {
      final door = _Door();
      final tools = toolsOn(door);
      final transform = ValueNotifier(TransformToolOptions.defaults);
      final other = TransformMode.values.firstWhere(
        (mode) => mode != transform.value.mode,
      );

      pressTool(TransformModePress(other), tool: tools, transform: transform);
      expect(door.waiting, isEmpty);
      expect(transform.value.mode, other);
    });

    test('a transform mode from another tool lands first, then sets its '
        'mode and brings the transform tool', () {
      final door = _Door();
      final tools = toolsOn(door, tool: CanvasTool.select);
      final transform = ValueNotifier(TransformToolOptions.defaults);
      final before = transform.value.mode;
      final other = TransformMode.values.firstWhere((mode) => mode != before);

      pressTool(TransformModePress(other), tool: tools, transform: transform);
      expect((transform.value.mode, tools.value.tool), (
        before,
        CanvasTool.select,
      ));

      door.open();
      expect((transform.value.mode, tools.value.tool), (
        other,
        CanvasTool.move,
      ));
    });
  });
}

/// A door that holds what it is to run until the test lets it.
final class _Door {
  final List<VoidCallback> waiting = [];

  void land(VoidCallback then) => waiting.add(then);

  void open() {
    final held = [...waiting];
    waiting.clear();
    for (final then in held) {
      then();
    }
  }
}
