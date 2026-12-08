import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/tree_nodes.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/services/se_name_tag_plan.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/playback/canvas_track_stack_view.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';

/// The editing canvas's own pictures of its frame — not a track stack's
/// cuts', the film it parks on or an O.L's other cut laid on its screen
/// ([theTrackStacksPictures]).
Finder theCanvasOwnPictures() => find.byWidgetPredicate(
  (widget) =>
      widget is FramePictureView && widget.key is! TrackStackPictureKey,
);

/// A track stack's pictures of its cuts — the film the canvas parks on, an
/// O.L's other cut laid on the canvas's screen
/// ([CanvasTrackStackView.shownOver]).
Finder theTrackStacksPictures() => find.byWidgetPredicate(
  (widget) => widget is FramePictureView && widget.key is TrackStackPictureKey,
);

/// The SE rows' name tags [pictures] lay, bottom to top — rows of their
/// frames ([CanvasNameTagRow]).
List<ResolvedSeNameTag> nameTagsLaidBy(
  WidgetTester tester,
  Finder pictures,
) => [
  for (final view in tester.widgetList<FramePictureView>(pictures))
    for (final node in preorderNodes(view.nodes))
      if (node case CompositeLeaf(payload: CanvasNameTagRow(:final tag))) tag,
];
