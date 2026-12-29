import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';

import '../../core/tree_nodes.dart';
import '../../models/bitmap_surface.dart';
import '../../models/composite_tree.dart';
import '../canvas/canvas_layer_stack_view.dart';
import '../editor_session_manager.dart';
import '../playback/playback_stillness.dart';
import '../sliced_value_listenable_builder.dart';
import 'shiage_view.dart';

/// What the finishing panel reads of the cels its checks look at: the cels
/// ([of] — [shiageCelsOf]), what they move with ([moves]: the frame stood
/// on, the row stood on, a write to a cel), and what a read waits for
/// between its slices ([giveWay]).
typedef ShiageCels = ({
  Listenable moves,
  List<BitmapSurface> Function(ShiageView view) of,
  Future<void> Function() giveWay,
});

/// The cels [session]'s finishing panel reads ([ShiageCels]) — what its
/// colour list counts and its gaps are marked over alike.
ShiageCels shiageCelsIn(EditorSessionManager session) => (
  moves: Listenable.merge([
    session.playheadCursors.cutFrame,
    session.standing.activeLayerListenable,
    session.renderCaches.brushFrameStore.celPixelRevision,
  ]),
  of: (view) => shiageCelsOf(session, view),
  giveWay: session.playbackRig.prerenderScheduler.untilHandUp,
);

/// The cels of the frame [session] stands on that [view]'s checks look at
/// ([ShiageView.looksAt]), each as the store holds it: what its colour list
/// counts (🗣️I-213 ⑤) and its gaps are marked over (③). The frame's own
/// rows — an onion ghost is none of
/// them, laid by a canvas over the stack ([EditingCanvas.stackAt] lays
/// none where it is handed none).
List<BitmapSurface> shiageCelsOf(
  EditorSessionManager session,
  ShiageView view,
) {
  final cut = session.activeCutOrNull;
  if (cut == null) {
    return const [];
  }
  final stack = session.editingCanvas.stackAt(
    cut: cut,
    frameIndex: session.currentFrameIndex,
    drawingLayerId: null,
  );
  final standing = session.activeLayerId;
  return [
    for (final node in preorderNodes(stack.nodes))
      if (node case CompositeLeaf(
        payload: CanvasLayerImageRequest(:final frameKey),
      ) when view.looksAt(frameKey.layerId, standing))
        ?session.renderCaches.celSurfaceIn(
          cut,
          frameKey.layerId,
          frameKey.pictureId.cel,
        ),
  ];
}

/// What [read] makes of the cels [view]'s checks look at ([cels]), shown
/// by [builder] — [none] till the first read lands. Read again as the cels
/// move, and as [by] does — what else the read is of —; a read asked
/// before the last lands for nothing, and what was read last stands till
/// the next lands. Held still while a run plays ([PlaybackStillness]), as
/// everything that answers for the frame the playhead stands on is.
class ShiageCelsRead<T> extends StatelessWidget {
  const ShiageCelsRead({
    super.key,
    required this.view,
    required this.cels,
    required this.read,
    required this.none,
    required this.builder,
    this.by,
  });

  final ShiageView view;
  final ShiageCels cels;

  /// What is made of the cels, [giveWay] asked between its slices.
  final Future<T> Function(
    List<BitmapSurface> cels,
    Future<void> Function() giveWay,
  )
  read;

  final T none;
  final Widget Function(BuildContext context, T read) builder;
  final Object? by;

  @override
  Widget build(BuildContext context) => SlicedListenableBuilder<_CelsShown>(
    listenable: cels.moves,
    slice: () => _CelsShown(cels.of(view)),
    stillWhile: PlaybackStillness.of(context),
    builder: (context, shown) => _Read<T>(
      asked: (shown, by),
      cels: shown.cels,
      giveWay: cels.giveWay,
      read: read,
      none: none,
      builder: builder,
    ),
  );
}

/// The cels a read is of — the same cels while each is the same surface:
/// a cel drawn on is a new one.
@immutable
final class _CelsShown {
  const _CelsShown(this.cels);

  final List<BitmapSurface> cels;

  static const _byIdentity = ListEquality<BitmapSurface>(IdentityEquality());

  @override
  bool operator ==(Object other) =>
      other is _CelsShown && _byIdentity.equals(other.cels, cels);

  @override
  int get hashCode => _byIdentity.hash(cels);
}

class _Read<T> extends StatefulWidget {
  const _Read({
    required this.asked,
    required this.cels,
    required this.giveWay,
    required this.read,
    required this.none,
    required this.builder,
  });

  /// What it is read of: another, and it is read again.
  final Object asked;
  final List<BitmapSurface> cels;
  final Future<void> Function() giveWay;
  final Future<T> Function(
    List<BitmapSurface> cels,
    Future<void> Function() giveWay,
  )
  read;
  final T none;
  final Widget Function(BuildContext context, T read) builder;

  @override
  State<_Read<T>> createState() => _ReadState<T>();
}

class _ReadState<T> extends State<_Read<T>> {
  late T _read = widget.none;

  /// The read asked last — one asked before it lands for nothing.
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_readAgain());
  }

  @override
  void didUpdateWidget(_Read<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asked != widget.asked) {
      unawaited(_readAgain());
    }
  }

  Future<void> _readAgain() async {
    final asked = ++_asked;
    final read = await widget.read(
      widget.cels,
      // The hand first, then the frame: a slice is read between two.
      () async {
        await widget.giveWay();
        await Future<void>.delayed(Duration.zero);
      },
    );
    if (mounted && asked == _asked) {
      setState(() => _read = read);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _read);
}
