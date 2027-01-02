import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/brush/canvas_traces.dart';
import 'package:anicel/src/ui/brush/selection_in_hand.dart';
import 'package:flutter_test/flutter_test.dart';

/// THE SELECTION THE APP'S VERBS REACH — the canvas's, or a sheet's once it
/// is pressed ([SelectionInHand]).
void main() {
  late CanvasSelectionCommands canvas;
  late CanvasSelectionCommands sheet;
  late SelectionInHand hand;
  setUp(() {
    canvas = CanvasSelectionCommands();
    sheet = CanvasSelectionCommands();
    hand = SelectionInHand(canvas)..join(sheet);
  });
  tearDown(() {
    hand.dispose();
    canvas.dispose();
    sheet.dispose();
  });

  CanvasSelectionRegion box(double side) => CanvasSelectionRegion.shape(
    CanvasSelectionShape.rect(left: 0, top: 0, right: side, bottom: side),
  );

  test('a sheet is in hand from its press, and the canvas again once it is '
      'gone or pressed', () async {
    final told = <CanvasSelectionCommands>[];
    hand.channel.addListener(() => told.add(hand.channel.value));
    expect(hand.now, same(canvas), reason: 'joining takes nothing up');

    sheet.whenPressed!();
    expect(hand.now, same(sheet));
    await pumpEventQueue();
    canvas.whenPressed!();
    expect(hand.now, same(canvas));
    await pumpEventQueue();
    sheet.whenPressed!();
    hand.leave(sheet);
    expect(hand.now, same(canvas));
    expect(sheet.whenPressed, isNull);
    await pumpEventQueue();
    expect(told, [same(sheet), same(canvas)]);
  });

  test('what another holds open is landed as one is pressed', () {
    final landed = <String>[];
    for (final (name, its) in [('canvas', canvas), ('sheet', sheet)]) {
      its.bind(
        its,
        hasSelection: () => false,
        deselect: () {},
        confirmPendingMove: () => landed.add(name),
      );
    }
    sheet.whenPressed!();
    expect(landed, ['canvas']);
    sheet.whenPressed!();
    expect(landed, ['canvas'], reason: 'its own goes on');
    canvas.whenPressed!();
    expect(landed, ['canvas', 'sheet']);
  });

  test('a deselect is of the last pressed that has a selection', () {
    canvas.setRegion(box(4));
    sheet.whenPressed!();
    expect(hand.selected, same(canvas));
    sheet.setRegion(box(8));
    expect(hand.selected, same(sheet));
    hand.selected.deselect();
    expect((canvas.hasRegion, sheet.hasRegion), (true, false));
  });

  test('a sheet\'s open trace is one the window\'s verbs ask after', () async {
    final traces = CanvasTraces(const [], inHand: hand);
    expect(traces.open, isNull);
    var told = 0;
    traces.changes.addListener(() => told += 1);
    sheet.addPolygonPoint(CanvasPoint(x: 1, y: 1));
    expect(traces.open, same(sheet));
    await pumpEventQueue();
    expect(told, greaterThan(0));
  });

  test('an inverse goes out to the wall of the canvas it stands on', () {
    PasteboardWall wall(int side) => CanvasSize(
      width: side,
      height: side,
    ).pasteboardAt(PasteboardReach.none);
    sheet.itsWall = () => wall(16);
    sheet.invertSelection(pasteboard: wall(64), reach: InvertReach.canvas);
    final bounds = sheet.region!.selectedBounds;
    expect((bounds.right, bounds.bottom), (16, 16));
  });
}
