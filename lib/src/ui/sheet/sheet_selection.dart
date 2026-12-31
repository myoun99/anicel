import '../../models/pasteboard_bounds.dart';
import '../../services/canvas_selection.dart' show SelectionMaskOptions;
import '../../services/canvas_selection_region.dart';
import '../../services/selection_clip.dart';
import 'sheet_stroke_across.dart' show paperOntoTheCelOf;
import 'sheet_windows.dart';

/// What is selected on a sheet, on its paper, in the paper's units.
typedef SheetSelected = ({
  CanvasSelectionRegion onPaper,
  SelectionMaskOptions options,
});

/// What each window of a sheet keeps of a mark, by window: what it shows,
/// and of that what is selected — the same clip for as long as both stand,
/// so what it makes on the engine is made once for every mark under it
/// ([SelectionClip.of]).
final class SheetKeeps {
  // Bounded by the sheet's windows: each writes over its own.
  final Map<
    String,
    ({
      SheetWindow window,
      CanvasSelectionRegion region,
      SheetSelected? selected,
      SelectionClip? clip,
    })
  >
  _kept = {};

  /// What [window] keeps of [region], what it shows of its cel, under
  /// [selected]; [wall] is its cel's.
  SelectionClip? of(
    SheetWindow window,
    CanvasSelectionRegion region, {
    required SheetSelected? selected,
    required PasteboardWall Function() wall,
  }) {
    final kept = _kept[window.id];
    if (kept != null &&
        kept.region == region &&
        kept.window.key == window.key &&
        kept.window.documentRect == window.documentRect &&
        identical(kept.selected?.onPaper, selected?.onPaper) &&
        kept.selected?.options == selected?.options) {
      return kept.clip;
    }
    final shown = SelectionClip.outline(region);
    final clip = selected == null
        ? shown
        : SelectionClip.both(
            shown,
            SelectionClip.of(
              selected.onPaper.mapped(paperOntoTheCelOf(window).apply),
              wall: wall(),
              options: selected.options,
            ),
          );
    _kept[window.id] = (
      window: window,
      region: region,
      selected: selected,
      clip: clip,
    );
    return clip;
  }
}
