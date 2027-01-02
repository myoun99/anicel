import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:flutter_test/flutter_test.dart';

/// A picture up on a panel's paper that stands 30 px right and 20 px down
/// of the view as it is — a frame drawn for a view the paper has left.
final class _APictureLeftBehind implements StandingPicture {
  @override
  CanvasViewport standingFor(CanvasViewport now) => leftBehind(now);

  @override
  Object? get heldBeneath => null;

  @override
  bool get isDrawnToBeBeneath => false;
}

/// Where the picture [leaveAPictureOn] leaves stands, the paper's view
/// being [now].
CanvasViewport leftBehind(CanvasViewport now) =>
    now.translated(dx: 30, dy: 20);

/// Leaves a picture behind on the paper [onThePaper] lies on — standing at
/// [leftBehind] of its view — and pumps the frame that lays it: the
/// paper's view as it is.
Future<CanvasViewport> leaveAPictureOn(
  WidgetTester tester,
  Finder onThePaper,
) async {
  final paper = PictureUpViewScope.paperOf(tester.element(onThePaper.first));
  expect(paper, isNotNull, reason: '⛔premise: $onThePaper finds its clock');
  paper!.clock
    ..carriedBy(_APictureLeftBehind())
    ..moved();
  await tester.pump();
  return paper.view;
}
