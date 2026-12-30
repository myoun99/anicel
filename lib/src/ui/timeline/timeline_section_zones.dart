import 'package:flutter/material.dart';

import 'layer_label_controls.dart' show SectionBandZone;
import 'property_lane_model.dart' show TimelineDisplayRow;
import 'timeline_row_edges.dart';
import 'timeline_section_policy.dart' show timelineSectionLabel;
import 'timeline_section_runs.dart';

/// The section ZONES over the rail rows' reserved band slots (UI-R7 #2):
/// one tinted zone per section run — the pre-R5 gutter bracket inside
/// the rows (upright label centered across the run, tap = section
/// flyout).
///
/// Fed the FULL display-row list, never the window (A3 2026-08-17): a
/// zone spans its section's first-to-last row in content coordinates, so
/// the label sits at the section's true middle and scrolls away with the
/// content instead of chasing the viewport, and a section scrolled out of
/// view keeps its bracket mounted (reserve space, swap content). The
/// x-sheet (full `entries`) and the storyboard (full group Column)
/// already anchor their bands this way — the three surfaces share the
/// same run functions on full lists now. Runs tile contiguously from row
/// zero ([timelineSectionRuns] assigns every row a section), so the
/// Column needs no leading spacer.
///
/// The layer panel's rows too, which stand in the same sections.
class TimelineSectionZones extends StatelessWidget {
  const TimelineSectionZones(this.rows, this.edges, {super.key});

  final List<TimelineDisplayRow> rows;
  final TimelineRowEdges edges;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final run in timelineSectionRuns(rows))
        KeyedSubtree(
          key: ValueKey<String>('section-bracket-${run.section.name}'),
          child: SectionBandZone(
            label: timelineSectionLabel(run.section),
            extent: timelineSectionRunExtent(run, edges),
          ),
        ),
    ],
  );
}
