import 'package:flutter/foundation.dart' show Listenable, ValueChanged;
import 'package:flutter/painting.dart' show Offset;

import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/track_matte.dart';
import '../../models/track_matte_resolve.dart' show trackMatteOf;

/// What a row's matte button shows of the matte that cuts it: that there is
/// one, and which side of it stays.
typedef LayerMatteFace = ({bool inverted});

/// [row]'s, asked of the STACK it stands in: a matte whose row is gone is
/// none ([trackMatteOf]). ⛔Not WHICH row, nor what of it cuts: neither is
/// drawn.
LayerMatteFace? layerMatteFaceOf(List<Layer> rows, Layer row) =>
    switch (trackMatteOf(rows, row)) {
      null => null,
      final matte => (inverted: matte.inverted),
    };

/// What a row's matte button, its list and a drag out of it ask and do —
/// each asked at the event, of the row it stands for then.
typedef LayerMatteHands = ({
  /// What the row is shown through now — null for none.
  TrackMatte? Function(LayerId row) matteOf,

  /// The rows that can lend it their shape, as its cut's stack has them.
  List<Layer> Function(LayerId row) rowsFor,

  /// The rows a press on it acts on — what a drag from its button links.
  List<Layer> Function(LayerId pressed) carried,

  /// Shown through [lent], or through none.
  void Function(LayerId pressed, LayerId? lent) pick,

  /// What of its matte cuts it.
  void Function(LayerId pressed, {bool? byLuminance, bool? inverted}) read,

  /// The row a drag from the button stands on and can be let go on — null
  /// for none.
  ValueChanged<LayerId?> over,
});

/// The hands of a button nothing presses — a row only drawn (the folded
/// panel's), which carries the column all the same.
final LayerMatteHands idleLayerMatteHands = (
  matteOf: (_) => null,
  rowsFor: (_) => const [],
  carried: (_) => const [],
  pick: (_, _) {},
  read: (_, {byLuminance, inverted}) {},
  over: (_) {},
);

/// A matte being drawn out of a row's button — settled as it lifts
/// (`OwningDraggable.onLift`), not as the button was built.
final class LayerMatteDrag {
  /// The row it is for.
  late LayerId row;

  /// Where on the screen the line of each row it links starts: that row's
  /// button (F-706).
  List<Offset> Function() from = () => const [];

  /// Told when those move under a pointer that stands still.
  Listenable? moved;
}
