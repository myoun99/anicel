import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The canvas panel's line from another start, on its deck — the last
/// stroke's (I-119), a gradient's press (F-641): the shape tool's line,
/// drawn by its painter.
const deckLineAntsKey = ValueKey<String>('line-from-another-start-ants');

/// The painter the deck's line is drawn with now.
SelectionAntsPainter deckLineAntsPainter(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find
                  .descendant(
                    of: find.byKey(deckLineAntsKey),
                    matching: find.byType(CustomPaint),
                  )
                  .first,
            )
            .painter!
        as SelectionAntsPainter;

/// What the deck's ants draw: the line and every copy of it.
List<List<CanvasPoint>> deckLineAnts(WidgetTester tester) =>
    deckLineAntsPainter(tester).openTrails;
