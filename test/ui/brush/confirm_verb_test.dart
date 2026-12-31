import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cel_text.dart';
import 'package:anicel/src/models/text_cel_style.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/last_stroke_slot.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/brush/canvas_traces.dart';
import 'package:anicel/src/ui/brush/selection_in_hand.dart';
import 'package:anicel/src/ui/brush/cel_text_commands.dart';
import 'package:anicel/src/ui/brush/confirm_verb.dart';
import 'package:anicel/src/ui/brush/transform_tool_options.dart';
import 'package:anicel/src/ui/canvas/selection_drag.dart' show TurningShape;
import 'package:anicel/src/ui/session/canvas_adjust.dart';

import '../../helpers/cel_text_hand.dart';

/// Which door 확정 opens — the ORDER is the law (confirm-button, 유저
/// 2026-09-24): an open polygon first (it is what the user is looking at),
/// then the transform tool's 적용 (and any transform still in play), and
/// only then the last stroke laid down again.
///
/// ⛔[ConfirmVerb.canConfirm] is pinned beside every press: the rail's ↵
/// reads it, and a lit button that does nothing is the bug it exists to
/// make impossible.
void main() {
  final selection = CanvasSelectionCommands();
  final lastStroke = LastStrokeSlot();
  final tool = ValueNotifier(BrushToolState.defaults);
  final options = ValueNotifier(TransformToolOptions.defaults);
  final adjust = CanvasAdjust();
  var landed = 0;
  final verb = ConfirmVerb(
    selection: SelectionInHand(selection),
    traces: CanvasTraces([selection]),
    text: CelTextCommands(),
    lastStroke: lastStroke,
    tool: tool,
    transformOptions: options,
    canvasAdjust: () => adjust,
    landCanvasAdjust: () => landed += 1,
  );
  final owner = Object();

  /// A shape let go and waiting for its angle (I-190-Q5).
  TurningShape aShapeLetGo() => TurningShape(
    (
      points: [
        CanvasPoint(x: 0, y: 0),
        CanvasPoint(x: 10, y: 0),
        CanvasPoint(x: 10, y: 10),
      ],
      closed: true,
    ),
    hand: CanvasPoint(x: 10, y: 10),
    carries: const [],
  );

  var applied = 0;
  var turnedLaid = 0;
  var reinputs = 0;
  var canApply = false;
  var sessionOpen = false;

  setUp(() {
    applied = 0;
    turnedLaid = 0;
    landed = 0;
    reinputs = 0;
    canApply = false;
    sessionOpen = false;
    adjust.end();
    tool.value = BrushToolState.defaults.copyWith(tool: CanvasTool.brush);
    selection
      ..abandonTrace()
      ..bind(
        owner,
        hasSelection: () => false,
        deselect: () {},
        drawTurned: (_) => turnedLaid += 1,
        closePolygon: () {
          selection.abandonPolygon();
          return true;
        },
        transformActive: () => sessionOpen,
        movePending: () => false,
        applyTransform: () => applied += 1,
        canApplyTransform: () => canApply,
      );
    lastStroke
      ..hold(
        BrushStrokeCommitData(
          sourceDabs: [
            BrushDab(
              center: CanvasPoint(x: 4, y: 4),
              color: 0xFF000000,
              size: 2,
              opacity: 1,
              flow: 1,
              hardness: 1,
              tipShape: BrushTipShape.round,
              pressure: 1,
              sequence: 0,
            ),
          ],
        ),
        step: null,
      )
      ..reinputHandler = () => reinputs += 1;
  });

  test('the normal state lays the last stroke down again', () {
    expect(verb.canConfirm, isTrue);
    verb.confirm();
    expect(reinputs, 1);
    expect(applied, 0);
  });

  // I-79: a canvas adjusted on the canvas is the mode the user stepped
  // into — 확정 lands it.
  test('🚨an open canvas adjust is what 확정 lands — before everything else',
      () {
    selection.addPolygonPoint(CanvasPoint(x: 0, y: 0));
    adjust.begin(
      CanvasEdgesDraft.of(
        const CutId('c'),
        const CanvasSize(width: 8, height: 8),
      ),
    );

    expect(verb.canConfirm, isTrue);
    verb.confirm();
    expect(landed, 1);
    expect(
      selection.hasOpenPolygon,
      isTrue,
      reason: '⛔the polygon waits: the adjust was the newer step',
    );
    expect(reinputs, 0);

    adjust.end();
    verb.confirm();
    expect(landed, 1, reason: 'closed, it is not what 확정 lands');
    expect(selection.hasOpenPolygon, isFalse);
  });

  test('an open polygon is closed first — and nothing else happens', () {
    selection.addPolygonPoint(CanvasPoint(x: 0, y: 0));
    expect(verb.canConfirm, isTrue);
    verb.confirm();
    expect(selection.hasOpenPolygon, isFalse, reason: '닫혔다');
    expect(reinputs, 0, reason: '⛔재입력이 끼어들지 않는다');
    expect(applied, 0);
  });

  // 🗣️I-190-Q5: a shape let go and waiting for its angle is an open trace
  // too, and what the user is looking at.
  test('a shape waiting for its angle is laid first — and nothing else '
      'happens', () {
    selection.holdTurningShape(aShapeLetGo());
    expect(verb.canConfirm, isTrue);
    verb.confirm();
    expect(turnedLaid, 1, reason: '놓였다');
    expect(selection.turningShape, isNull);
    expect(reinputs, 0, reason: '⛔재입력이 끼어들지 않는다');
    expect(applied, 0);
  });

  test('a shape let go to wait for its angle is heard by the doors that '
      'show 확정', () async {
    // A channel tells on a microtask: what setUp had on its way is told
    // before anything is listened for.
    await Future<void>.delayed(Duration.zero);
    var told = false;
    void tell() => told = true;
    verb.changes.addListener(tell);
    addTearDown(() => verb.changes.removeListener(tell));

    selection.holdTurningShape(aShapeLetGo());
    await Future<void>.delayed(Duration.zero);

    expect(told, isTrue);
  });

  test("a viewer's trace is heard by the doors that show 확정 (F-380)", () async {
    final viewer = CanvasSelectionCommands();
    final withAViewer = ConfirmVerb(
      selection: SelectionInHand(selection),
      traces: CanvasTraces([selection, viewer]),
      text: CelTextCommands(),
      lastStroke: lastStroke,
      tool: tool,
      transformOptions: options,
      canvasAdjust: () => adjust,
      landCanvasAdjust: () {},
    );
    // A channel tells on a microtask: what the canvas's had on its way is
    // told before anything is listened for.
    await Future<void>.delayed(Duration.zero);
    var told = false;
    withAViewer.changes.addListener(() => told = true);

    viewer.addPolygonPoint(CanvasPoint(x: 0, y: 0));
    await Future<void>.delayed(Duration.zero);

    expect(told, isTrue);
  });

  test('🚨a text in hand is what a confirm lets go of — before 적용, before '
      'the last stroke: neither is laid down under it', () {
    final text = CelTextCommands();
    addTearDown(text.dispose);
    final hand = textHand(
      bake: bakesAtOnce,
      text: CelTextContent(
        spans: const [
          CelTextSpan(text: 'ab', style: TextLetterStyle(fontSize: 8)),
        ],
        anchor: CanvasPoint(x: 8, y: 8),
      ),
    );
    text.bind(hand.tool);
    final withAText = ConfirmVerb(
      selection: SelectionInHand(selection),
      traces: CanvasTraces([selection]),
      text: text,
      lastStroke: lastStroke,
      tool: tool,
      transformOptions: options,
      canvasAdjust: () => adjust,
      landCanvasAdjust: () => landed += 1,
    );
    expect(hand.tool.session, isNotNull, reason: '⛔fixture: in hand');

    expect(withAText.canConfirm, isTrue);
    withAText.confirm();

    expect(hand.tool.session, isNull, reason: 'let go of');
    expect(reinputs, 0, reason: '⛔재입력이 끼어들지 않는다');
    expect(applied, 0);
  });

  test('the transform tool asks 적용 — and is grey when 적용 has nothing', () {
    tool.value = tool.value.copyWith(tool: CanvasTool.move);
    expect(verb.canConfirm, isFalse, reason: '⛔재입력으로 새지 않는다');
    verb.confirm();
    expect(reinputs, 0);
    expect(applied, 0);

    canApply = true;
    expect(verb.canConfirm, isTrue);
    verb.confirm();
    expect(applied, 1);
    expect(reinputs, 0);
  });

  test('a transform still in play under another tool is 적용\'s too', () {
    sessionOpen = true;
    canApply = true;
    verb.confirm();
    expect(applied, 1);
    expect(reinputs, 0, reason: '⛔세션 위에 스트로크를 덮지 않는다');
  });

  test('with no canvas to lay the stroke on, it is grey', () {
    lastStroke.reinputHandler = null;
    expect(verb.canConfirm, isFalse, reason: '받을 캔버스가 없다');
    verb.confirm();
    expect(reinputs, 0);
  });
}
