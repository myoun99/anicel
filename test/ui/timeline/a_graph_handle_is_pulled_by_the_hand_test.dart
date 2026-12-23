import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/input/value_control_pointers.dart';
import 'package:anicel/src/ui/timeline/lane_graph.dart' show LaneGraphMode;
import 'package:anicel/src/ui/timeline/lane_graph_snap.dart'
    show LaneGraphSnap, LaneGraphSnapLine, laneGraphUnsnapped;
import 'package:anicel/src/ui/timeline/property_lane_model.dart'
    show laneGroupKey;
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart'
    show LaneEditPreview;
import 'package:anicel/src/ui/timeline/timeline_lane_graph.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

import '../../helpers/a_lane_key_picked.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';

/// **I-89 ③ — a header graph's handle is pulled by the hand.**
///
/// The mock (5판): an ease's handle dragged bends its segment. The press is
/// the handle's — it takes the gesture, as every grip's press does — the
/// pull is shown while the hand is on it, under the hand, and its drop is
/// the key window's write (`a_graph_handle_writes_what_the_key_window_
/// writes_test` pins the scope that write takes).
void main() {
  tearDown(debugClearValueControlPointers);

  testWidgets('pulled, a handle stays under the hand and shows its ease '
      'without writing it — though it bends its line past what the line was '
      'fitted to; let go of, it writes what it showed, in one undo', (
    tester,
  ) async {
    final s = await _pump(tester);
    await _openTheGraph(tester, s);
    final taken = _handleOf(tester, 'timeline');
    final start = _handleOnScreen(tester, 'timeline');
    // Along the segment, and three times its rise across: the far key's
    // value is left behind.
    final (:from, :to) = taken.across;
    final pull = Offset(24, from + 3 * (to - from) - taken.at.dy);

    final gesture = await tester.startGesture(
      // Off its middle: the handle goes as far as the hand does, and does
      // not jump to it.
      start + const Offset(2, 1),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(pull / 2);
    await tester.pump();
    await gesture.moveBy(pull / 2);
    await tester.pump();

    expect(s.dragPreview.value, isA<LaneEditPreview>());
    expect(_leaving(s), const EaseSide(), reason: 'shown, not written');
    final bent = _graphOf(tester, 'timeline').painter.own.single.lane.curve!;
    expect(
      [
        for (var frame = 1; frame < 8; frame += 1)
          bent.at(frame.toDouble()).single,
      ].reduce(math.max),
      greaterThan(45),
      reason: '⛔전제: bent past the far key\'s value, where a line fitted '
          'again would stretch to take it in',
    );
    expect(
      _handleOnScreen(tester, 'timeline'),
      offsetMoreOrLessEquals(start + pull, epsilon: 0.5),
      reason: 'held to the fit it was taken at, the line does not slide '
          'from under the hand that bends it',
    );
    final shown = (s.dragPreview.value! as LaneEditPreview)
        .row!
        .transformTrack
        .rotation
        .keyAt(0)!
        .outgoing;

    await gesture.up();
    await tester.pumpAndSettle();
    expect(s.dragPreview.value, isNull);
    expect(_leaving(s), shown, reason: 'the drop writes what was shown');
    expect(
      (_leaving(s) as EaseSide).influence,
      greaterThan(EaseSide.easeInfluence),
      reason: 'pulled on along the segment',
    );
    s.undo();
    expect(_leaving(s), const EaseSide());
  });

  testWidgets('a pull on a handle is the handle\'s: the rows do not scroll '
      'under it', (tester) async {
    final s = await _pump(tester, under: 12);
    await _openTheGraph(tester, s);
    final rows = _rowsScroll(tester);
    final frames = _framesScroll(tester);
    rows.jumpTo(0);
    await tester.pump();
    expect(rows.maxScrollExtent, greaterThan(100), reason: '⛔전제');
    final start = _handleOnScreen(tester, 'timeline');

    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    for (var step = 0; step < 6; step += 1) {
      await gesture.moveBy(const Offset(-6, 12));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(rows.pixels, 0, reason: 'not along the layers');
    expect(frames.pixels, 0, reason: 'nor along the frames');
    expect(_leaving(s), isNot(const EaseSide()), reason: 'the pull bent it');
  });

  testWidgets('a press beside a handle is not the handle\'s: it falls to what '
      'lies under — a finger that does not draw scrolls the rows there', (
    tester,
  ) async {
    // Where one finger draws, it boxes there as a mouse does (I-3 ⑤).
    AppInput.settings.value = AppInput.settings.value.copyWith(
      touchDragOneFinger: CanvasTouchDragAction.flip,
    );
    addTearDown(
      () => AppInput.settings.value = AppInputSettings.testCorpusBaseline,
    );
    final s = await _pump(tester, under: 12);
    await _openTheGraph(tester, s);
    final rows = _rowsScroll(tester);
    rows.jumpTo(0);
    await tester.pump();
    expect(rows.maxScrollExtent, greaterThan(100), reason: '⛔전제');
    final start = _handleOnScreen(tester, 'timeline');

    final gesture = await tester.startGesture(
      // Past the disc it is taken in, 8 round (H79-Q2 「16px」). ↩️Past
      // its circle and its ink, 4.5 + 0.8 round (F-262).
      start + const Offset(0, 9),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    for (var step = 0; step < 6; step += 1) {
      await gesture.moveBy(const Offset(0, -12));
      await tester.pump();
    }
    expect(s.dragPreview.value, isNot(isA<LaneEditPreview>()));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(rows.pixels, greaterThan(0));
    expect(_leaving(s), const EaseSide());
  });

  testWidgets('a graph shut under the hand drops what its handle showed, and '
      'writes nothing', (tester) async {
    final s = await _pump(tester);
    await _openTheGraph(tester, s);
    final undoable = s.historyManager.canUndo;
    final gesture = await tester.startGesture(
      _handleOnScreen(tester, 'timeline'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(const Offset(20, -20));
    await tester.pump();
    expect(s.dragPreview.value, isA<LaneEditPreview>(), reason: '⛔전제');

    final graphs = s.railView.laneGraphs;
    graphs.value = graphs.value.copyWith(open: const {});
    await tester.pump();
    await tester.pump();
    expect(
      s.dragPreview.value,
      isNull,
      reason: 'dropped once the tree settled',
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_leaving(s), const EaseSide());
    expect(s.historyManager.canUndo, undoable);
  });

  testWidgets('in a speed graph too: the handle stays under the hand, and '
      'its drop writes the speed the hand stood at (I-89-Q5 B)', (
    tester,
  ) async {
    final s = await _pump(tester);
    await _openTheGraph(tester, s);
    await _tap(
      tester,
      'timeline-lane-graph-plot-${LaneGraphMode.speed.name}-$_transformGroup',
    );
    // Shown, the pill scrolled the frames: back to their start, where the
    // handle stands clear of the rail's edge.
    _framesScroll(tester).jumpTo(0);
    await tester.pump();
    final taken = _handleOf(tester, 'timeline');
    expect(taken.mode, LaneGraphMode.speed, reason: '⛔전제');
    final start = _handleOnScreen(tester, 'timeline');
    // Straight up, from still to half the segment's average speed.
    final (:from, :to) = taken.across;
    final pull = Offset(0, (to - from) / 2);

    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(pull / 2);
    await tester.pump();
    await gesture.moveBy(pull / 2);
    await tester.pump();
    expect(
      _handleOnScreen(tester, 'timeline'),
      offsetMoreOrLessEquals(start + pull, epsilon: 0.5),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    final written = _leaving(s) as EaseSide;
    expect(written.influence, closeTo(EaseSide.easeInfluence, 1e-6));
    expect(written.speed, closeTo(0.5, 1e-6));
  });

  testWidgets('on the sheet, the timeline turned a quarter clockwise, the '
      'handle stays under the hand too', (tester) async {
    final s = await _pump(tester, tall: true);
    await _openTheGraph(tester, s);
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-orientation-toggle-button')),
    );
    await tester.pumpAndSettle();
    final start = _handleOnScreen(tester, 'xsheet');
    const pull = Offset(30, 18);

    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(pull);
    await tester.pump();
    expect(
      _handleOnScreen(tester, 'xsheet'),
      offsetMoreOrLessEquals(start + pull, epsilon: 0.5),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_leaving(s), isNot(const EaseSide()));
  });

  // 🗣️(유저 2026-12-20, 채팅): 「우리앱엔 그리고 fx에서 그래프모드에서 보간을
  // 핸들로 조정하는건 없나? ae에없나?」 — a new key is straight, and a graph
  // of straight keys offered no handle at all: only the key window made one.
  for (final kind in [
    PointerDeviceKind.mouse,
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
  ]) {
    testWidgets('a straight key picked in the graph offers its handle, and '
        'pulled it is an ease under the hand, in one undo — ${kind.name}', (
      tester,
    ) async {
      final s = await _pump(tester);
      await _openTheGraph(tester, s);
      KeySide arriving() => s.requireActiveCut.layers
          .byId(_drawId)!
          .transformTrack
          .rotation
          .keyAt(8)!
          .incoming;
      Iterable<LaneGraphHandle> made() {
        final (:painter, :box) = _graphOf(tester, 'timeline');
        return painter.handlesIn(box.size).where((handle) => handle.frame == 8);
      }

      expect(arriving(), KeySide.linear, reason: '⛔전제');
      expect(made(), isEmpty);
      final (:painter, :box) = _graphOf(tester, 'timeline');
      final key = painter
          .keysIn(box.size)
          .firstWhere((key) => key.frame == 8);
      await tester.tapAt(box.localToGlobal(key.at), kind: kind);
      await tester.pumpAndSettle();
      final handle = made().single;
      expect((handle.frame, handle.leaving), (8, false));

      final gesture = await tester.startGesture(
        box.localToGlobal(handle.at),
        kind: kind,
      );
      await tester.pump();
      for (var step = 0; step < 4; step += 1) {
        await gesture.moveBy(const Offset(-6, 9));
        await tester.pump();
      }
      expect(arriving(), KeySide.linear, reason: 'shown, not written');
      final (painter: pulling, box: _) = _graphOf(tester, 'timeline');
      expect(
        pulling
            .handlesIn(box.size)
            .firstWhere((handle) => handle.frame == 8)
            .at,
        offsetMoreOrLessEquals(
          handle.at + const Offset(-24, 36),
          epsilon: 0.5,
        ),
        reason: 'under the hand',
      );
      await gesture.up();
      await tester.pumpAndSettle();
      final written = arriving() as EaseSide;
      expect(written.influence, greaterThan(linearKeyHandle.influence));
      expect(written.speed, isNot(closeTo(1, 0.1)));
      expect(_leaving(s), const EaseSide(), reason: 'the other key stands');

      s.undo();
      expect(arriving(), KeySide.linear);
    });
  }

  // 🔬After Effects 2027, by hand (12-22): a plain pull of a smooth key's
  // handle takes its other side's along and a split one's goes alone; Alt
  // held before the press turns which; taken up after it, Alt does nothing.
  for (final (mode, split, alt, together) in [
    for (final mode in LaneGraphMode.values) ...[
      (mode, false, _Alt.none, true),
      (mode, false, _Alt.before, false),
      (mode, false, _Alt.after, true),
      (mode, true, _Alt.none, false),
      (mode, true, _Alt.before, true),
      (mode, true, _Alt.after, false),
    ],
  ]) {
    testWidgets('a ${split ? 'split' : 'smooth'} key\'s handle pulled '
        '${switch (alt) {
          _Alt.none => 'plainly',
          _Alt.before => 'with Alt held first',
          _Alt.after => 'and Alt held then',
        }} takes ${together ? 'both sides' : 'its own side'} — '
        '${mode.name}', (tester) async {
      final s = await _pump(tester, rotation: _through8(split: split));
      await _openTheGraph(tester, s, picked: 8);
      if (mode == LaneGraphMode.speed) {
        await _plotSpeed(tester);
      }
      final before = _sidesAt8(s);
      if (alt == _Alt.before) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      }
      final gesture = await tester.startGesture(
        _sideOnScreen(tester, 8, leaving: true),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      if (alt == _Alt.after) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      }
      for (var step = 0; step < 4; step += 1) {
        await gesture.moveBy(const Offset(2, -6));
        await tester.pump();
      }
      await gesture.up();
      if (alt != _Alt.none) {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      }
      await tester.pumpAndSettle();

      final after = _sidesAt8(s);
      expect(after.outgoing, isNot(before.outgoing));
      if (together) {
        // 5 a frame on average either way: one share is one speed.
        expect(
          (after.incoming as EaseSide).speed,
          closeTo((after.outgoing as EaseSide).speed, 1e-9),
        );
      } else {
        expect(after.incoming, before.incoming);
      }
      s.undo();
      expect(_sidesAt8(s), before);
    });
  }

  testWidgets('with Shift held a value graph\'s handle stands level with its '
      'key, reaching as far as the hand', (tester) async {
    final s = await _pump(tester);
    await _openTheGraph(tester, s);
    final cell = _graphOf(
      tester,
      'timeline',
    ).painter.frameAxis.geometry.value.frameCellExtent;
    final gesture = await tester.startGesture(
      _handleOnScreen(tester, 'timeline'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(Offset(cell, -40));
    await tester.pump();
    final free = (s.dragPreview.value! as LaneEditPreview)
        .row!
        .transformTrack
        .rotation
        .keyAt(0)!
        .outgoing;
    expect((free as EaseSide).speed, greaterThan(0.1), reason: '⛔전제');
    // Taken up with the hand on it, Shift works too.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await gesture.moveBy(Offset(cell, -10));
    await tester.pump();
    await gesture.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    final side = _leaving(s) as EaseSide;
    expect(side.speed, closeTo(0, 1e-9));
    expect(
      side.influence,
      closeTo(EaseSide.easeInfluence + 2 / 8, 0.03),
      reason: 'two frames of eight further',
    );
  });

  testWidgets('with Shift held a speed graph\'s handle snaps to still and to '
      'another key\'s speed, on a line drawn there; off both it goes with '
      'the hand', (tester) async {
    final s = await _pump(tester, rotation: _through8(split: true));
    await _openTheGraph(tester, s, picked: 8);
    await _plotSpeed(tester);
    final (:painter, :box) = _graphOf(tester, 'timeline');
    // The keys on 0 and 24, straight: 5 a frame, less what 8 eases of it.
    final level = painter
        .keysIn(box.size)
        .firstWhere((key) => key.frame == 24)
        .at
        .dy;
    final still = painter.handlesIn(box.size).first.across.from;
    final press = box.globalToLocal(_sideOnScreen(tester, 8, leaving: true));
    LaneGraphSnap? snapped() => switch (tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.descendant(
              of: find.byKey(
                ValueKey<String>('timeline-lane-graph-$_transformGroup'),
              ),
              matching: find.byType(LaneGraphPicture),
            ),
            matching: find.byType(CustomPaint),
          ),
        )
        .foregroundPainter) {
      final LaneGraphSnapLine line => line.snap,
      _ => null,
    };
    double shownAt() => _graphOf(tester, 'timeline').painter
        .handlesIn(box.size)
        .singleWhere((handle) => handle.frame == 8 && handle.leaving)
        .at
        .dy;

    expect((press.dy - level).abs(), greaterThan(20), reason: '⛔전제');
    expect((still - level).abs(), greaterThan(30), reason: '⛔전제');
    final gesture = await tester.startGesture(
      box.localToGlobal(press),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    Future<void> to(double across) async {
      await gesture.moveTo(box.localToGlobal(Offset(press.dx + 4, across)));
      await tester.pump();
    }

    await to(level + 5);
    expect(snapped(), (time: null, across: level));
    expect(shownAt(), closeTo(level, 1e-6));
    await to(still - 5);
    expect(snapped(), (time: null, across: still));
    expect(shownAt(), closeTo(still, 1e-6));
    final between = (level + still) / 2;
    await to(between);
    expect(snapped(), laneGraphUnsnapped);
    expect(shownAt(), closeTo(between, 1e-6));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await to(still - 5);
    expect(snapped(), laneGraphUnsnapped, reason: 'Shift let go of');
    expect(shownAt(), closeTo(still - 5, 1e-6));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(snapped(), isNull, reason: 'the line goes with the hand');
  });

  // ↩️A graph was fitted to its line alone: a handle let go of past its box
  // stood out there, and only an undo brought it back.
  for (final (grid, mode) in [
    for (final grid in ['timeline', 'xsheet'])
      for (final mode in LaneGraphMode.values) (grid, mode),
  ]) {
    testWidgets('🎯let go of four boxes out, a handle stands inside its '
        'graph and is pulled back — ${mode.name}, $grid', (tester) async {
      final sheet = grid == 'xsheet';
      final s = await _pump(tester, tall: sheet);
      await _openTheGraph(tester, s);
      if (mode == LaneGraphMode.speed) {
        await _tap(
          tester,
          'timeline-lane-graph-plot-${mode.name}-$_transformGroup',
        );
        _framesScroll(tester).jumpTo(0);
        await tester.pump();
      }
      if (sheet) {
        await _tap(tester, 'timeline-orientation-toggle-button');
      }
      expect(_handleOf(tester, grid).mode, mode, reason: '⛔전제');
      final depth = switch (_graphOf(tester, grid).box.size) {
        final size => sheet ? size.width : size.height,
      };

      // The high values' way: up the timeline's, right across the sheet's.
      // And a speed graph's all the way in to its key: its line runs as
      // high as a handle that reaches some way along it, and turns before
      // that beside one that reaches hardly at all.
      final stood = _handleOf(tester, grid);
      final inward = switch (mode) {
        LaneGraphMode.value => 0.0,
        LaneGraphMode.speed =>
          sheet ? stood.key.dy - stood.at.dy : stood.key.dx - stood.at.dx,
      };
      await _pull(
        tester,
        grid,
        sheet ? Offset(4 * depth, inward) : Offset(inward, -4 * depth),
      );
      final pulled = _leaving(s) as EaseSide;
      if (mode == LaneGraphMode.speed) {
        expect(
          pulled.influence,
          EaseSide.leastInfluence,
          reason: '⛔전제: in to its key',
        );
      }
      // A speed graph runs to its line's fastest, about twice its even
      // speed: four boxes of it.
      expect(
        pulled.speed,
        greaterThan(mode == LaneGraphMode.value ? 10 : 7),
        reason: '⛔전제: written so far',
      );

      final (:painter, :box) = _graphOf(tester, grid);
      final out = _handleOf(tester, grid);
      expect(
        (Offset.zero & box.size).contains(out.at),
        isTrue,
        reason: '${out.at} in ${box.size}',
      );
      expect(painter.handleAt(out.at, box.size)?.frame, 0);

      // Back on its key's level, as far along as it was: as it stood.
      await _pull(tester, grid, switch (mode) {
        LaneGraphMode.value =>
          sheet
              ? Offset(out.key.dx - out.at.dx, 0)
              : Offset(0, out.key.dy - out.at.dy),
        LaneGraphMode.speed =>
          sheet
              ? Offset(
                  out.across.from - out.at.dx,
                  stood.at.dy - out.at.dy,
                )
              : Offset(
                  stood.at.dx - out.at.dx,
                  out.across.from - out.at.dy,
                ),
      });
      final back = _leaving(s) as EaseSide;
      expect(back.speed, closeTo(0, 1e-6));
      expect(back.influence, closeTo(EaseSide.easeInfluence, 1e-6));
    });
  }
}

/// Rotation on 0 · 8 · 24: 5 a frame each way through 8, whose two sides
/// ease at half of it — a smooth key — or, [split], at two speeds.
PropertyTrack<double> _through8({bool split = false}) => PropertyTrack<double>()
    .withKey(0, 0)
    .withKey(
      8,
      40,
      incoming: const EaseSide(influence: 0.4, speed: 0.5),
      outgoing: EaseSide(influence: 0.4, speed: split ? 2 : 0.5),
    )
    .withKey(24, 120);

/// The key on 8's two sides as written.
({KeySide incoming, KeyExit outgoing}) _sidesAt8(EditorSessionManager s) {
  final key = s.requireActiveCut.layers
      .byId(_drawId)!
      .transformTrack
      .rotation
      .keyAt(8)!;
  return (incoming: key.incoming, outgoing: key.outgoing);
}

/// The timeline graph's handle of the key on [frame] that says [leaving], on
/// the screen.
Offset _sideOnScreen(
  WidgetTester tester,
  int frame, {
  required bool leaving,
}) {
  final (:painter, :box) = _graphOf(tester, 'timeline');
  return box.localToGlobal(
    painter
        .handlesIn(box.size)
        .singleWhere(
          (handle) => handle.frame == frame && handle.leaving == leaving,
        )
        .at,
  );
}

Future<void> _plotSpeed(WidgetTester tester) async {
  await _tap(
    tester,
    'timeline-lane-graph-plot-${LaneGraphMode.speed.name}-$_transformGroup',
  );
  _framesScroll(tester).jumpTo(0);
  await tester.pump();
}

/// [grid]'s one handle pulled [by], and let go of.
Future<void> _pull(WidgetTester tester, String grid, Offset by) async {
  final gesture = await tester.startGesture(
    _handleOnScreen(tester, grid),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  for (var step = 0; step < 4; step += 1) {
    await gesture.moveBy(by / 4);
    await tester.pump();
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

/// When Alt is held to a pull: not at all, before its press or after it.
enum _Alt { none, before, after }

const _drawId = LayerId('draw');

String get _transformGroup =>
    laneGroupKey(_drawId, transformGroupHeaderLane.laneId);

/// [grid]'s graph as it is drawn: the painter, and the box it paints.
({TimelineLaneGraphPainter painter, RenderBox box}) _graphOf(
  WidgetTester tester,
  String grid,
) {
  final paint = find.descendant(
    of: find.descendant(
      of: find.byKey(ValueKey<String>('$grid-lane-graph-$_transformGroup')),
      matching: find.byType(LaneGraphPicture),
    ),
    matching: find.byType(CustomPaint),
  );
  return (
    painter:
        tester.widget<CustomPaint>(paint).painter! as TimelineLaneGraphPainter,
    box: tester.renderObject<RenderBox>(paint),
  );
}

/// [grid]'s graph's one handle — Rotation's key on 0, picked, leaving.
LaneGraphHandle _handleOf(WidgetTester tester, String grid) {
  final (:painter, :box) = _graphOf(tester, grid);
  final handle = painter.handlesIn(box.size).single;
  expect((handle.frame, handle.leaving), (0, true), reason: '⛔전제');
  return handle;
}

/// Where [grid]'s graph shows its one handle, on the screen.
Offset _handleOnScreen(WidgetTester tester, String grid) =>
    _graphOf(tester, grid).box.localToGlobal(_handleOf(tester, grid).at);

KeyExit _leaving(EditorSessionManager s) => s.requireActiveCut.layers
    .byId(_drawId)!
    .transformTrack
    .rotation
    .keyAt(0)!
    .outgoing;

ScrollPosition _rowsScroll(WidgetTester tester) => _scrollOf(
  tester,
  'timeline-frame-rows-scroll-body',
  Axis.vertical,
);

ScrollPosition _framesScroll(WidgetTester tester) => _scrollOf(
  tester,
  'timeline-frame-rows-scroll-body',
  Axis.horizontal,
);

/// The scroll along [axis] that holds the [key]ed body.
ScrollPosition _scrollOf(WidgetTester tester, String key, Axis axis) => tester
    .stateList<ScrollableState>(
      find.ancestor(
        of: find.byKey(ValueKey<String>(key)),
        matching: find.byType(Scrollable),
      ),
    )
    .firstWhere((scroll) => scroll.position.axis == axis)
    .position;

/// The drawing's lanes twirled open and its Transform graph with them, its
/// Rotation stood on — the one lane the graph then draws — and its key on
/// [picked] picked, for its handles to show.
Future<void> _openTheGraph(
  WidgetTester tester,
  EditorSessionManager s, {
  int picked = 0,
}) async {
  await _tapNamed(tester, 'timeline-lane-toggle-${_drawId.value}');
  await _tapNamed(
    tester,
    'timeline-lane-group-toggle-draw-${transformGroupHeaderLane.laneId}',
  );
  await _tapNamed(
    tester,
    'timeline-lane-group-graph-draw-${transformGroupHeaderLane.laneId}',
  );
  s.standOnRow(const LaneRowAddress(_drawId, 'rotation'));
  s.laneRangeSelection.value = laneKeyPicked(_drawId, 'rotation', picked);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String key) async {
  final button = find.byKey(ValueKey<String>(key));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _tapNamed(WidgetTester tester, String name) async {
  final button = find.named(name);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

/// The timeline tab alone ([pumpTimelineHost]), as the app's window of
/// 1400 × 1200 laid it — the graph's handles are the panel's. [tall]: as
/// one twice as tall did — the sheet stands the rail up as its header.
/// [under]: that many layers' rows under the drawing's. [rotation]: the
/// drawing's, where not its keys on 0 — easing out — and 8.
Future<EditorSessionManager> _pump(
  WidgetTester tester, {
  bool tall = false,
  int under = 0,
  PropertyTrack<double>? rotation,
}) => pumpTimelineHost(
  tester,
  _project(under: under, rotation: rotation),
  surface: Size(870, tall ? 610 : 546),
);

Project _project({
  required int under,
  required PropertyTrack<double>? rotation,
}) => Project(
  id: const ProjectId('graph-handle'),
  name: 'Graph Handle',
  createdAt: DateTime.utc(2026, 10, 11),
  tracks: [
    Track(
      id: const TrackId('t'),
      name: 'V',
      cuts: [
        Cut(
          id: const CutId('c'),
          name: 'C',
          duration: 48,
          canvasSize: const CanvasSize(width: 640, height: 360),
          camera: CutCamera.empty(),
          layers: [
            // The list runs bottom up: these stand under the drawing.
            for (var index = 0; index < under; index += 1)
              Layer(
                id: LayerId('under-$index'),
                name: 'Under $index',
                frames: const [],
              ),
            Layer(
              id: _drawId,
              name: 'Drawing',
              frames: const [],
              transformTrack: TransformTrack.empty().copyWith(
                rotation:
                    rotation ??
                    PropertyTrack<double>()
                        .withKey(0, 0, outgoing: const EaseSide())
                        .withKey(8, 45),
              ),
            ),
          ],
        ),
      ],
    ),
  ],
);
