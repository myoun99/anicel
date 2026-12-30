import 'layer_effect.dart';
import 'project.dart';

/// A row with effects on it: the cut it is in — none for a track's own, which
/// lie over all of its cuts —, what it is called, and them.
typedef RowOfEffects = ({
  String? cut,
  String row,
  List<LayerEffect> effects,
});

/// The rows of [project] that have effects, as its timelines show them: of
/// each track its own first, then each cut's from the top down.
List<RowOfEffects> effectsByRow(Project project) => [
  for (final track in project.timelines.expand((timeline) => timeline.tracks))
    ...[
      (cut: null, row: track.name, effects: track.effects),
      for (final sound in track.seLayers)
        (cut: null, row: sound.name, effects: sound.effects),
      for (final cut in track.cuts)
        for (final row in cut.layers.reversed)
          (cut: cut.name, row: row.name, effects: row.effects),
    ].where((row) => row.effects.isNotEmpty),
];
