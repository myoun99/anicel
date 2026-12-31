import 'package:flutter/widgets.dart';

import '../../models/bitmap_surface.dart';
import '../canvas/active_stroke_overlay.dart';
import '../canvas/bitmap_surface_painter.dart';
import '../canvas/content_marks.dart' show ContentHeld;
import '../told_outside_the_build.dart';
import 'sheet_windows.dart';

/// Each ink window's live stroke, by window — the one its view writes into
/// ([SheetInkLayer]) and its screen shows ([SheetInkScreens]); a picture's
/// is its own ([SheetPictureWindow.overlay]). Held by the sheet's host,
/// above both: let go with it, after every view and screen under it (the
/// conte's pictures' law, `ConteTabHost._strokes`).
final class SheetInkStrokes {
  final Map<String, ActiveStrokeOverlayModel> _byWindow = {};

  /// [window]'s stroke — made the first time it is asked for.
  ActiveStrokeOverlayModel of(SheetWindow window) =>
      window.overlay ??
      _byWindow.putIfAbsent(window.id, ActiveStrokeOverlayModel.new);

  /// What a tool holds off the cels, not landed yet ([ContentHeld]).
  ContentHeld? _held;

  /// Told when what is held of the cels is another: the screens and the
  /// live pictures are painted anew.
  Listenable get heldMoved => _heldMoved;
  final _HeldMoved _heldMoved = _HeldMoved();

  void shows(ContentHeld? held) {
    if (held == null && _held == null) {
      return;
    }
    _held = held;
    tellOutsideTheBuild(_heldMoved.tell);
  }

  /// [surface], [window]'s cel, as it shows now: the stroke on it, and what
  /// a tool holds of it. [kept] itself where it paints that very thing.
  BitmapSurfacePainter paintedOn(
    SheetWindow window,
    BitmapSurface surface, {
    BitmapSurfacePainter? kept,
  }) {
    final shown = _held?.under(window.key, surface) ?? surface;
    final over = _held?.over(window.key);
    final floats = _held?.floats(window.key);
    final painted = kept == null ? null : _paints[kept];
    if (kept != null &&
        painted != null &&
        identical(painted, shown) &&
        // By its cel too: a painter draws its own cel's row and no other's.
        kept.lineage == window.key.cel &&
        identical(kept.landingPreview, over) &&
        identical(kept.floats, floats)) {
      return kept;
    }
    final painter = BitmapSurfacePainter(
      surface: shown,
      overlayModel: of(window),
      landingPreview: over,
      floats: floats,
      showTransparentBackground: false,
      lineage: window.key.cel,
    );
    _paints[painter] = shown;
    return painter;
  }

  /// The surface each painter was made of — its own has the texts laid.
  static final Expando<BitmapSurface> _paints = Expando();

  void dispose() {
    for (final stroke in _byWindow.values) {
      stroke.dispose();
    }
    _byWindow.clear();
    _heldMoved.dispose();
  }
}

final class _HeldMoved extends ChangeNotifier {
  bool _gone = false;

  void tell() {
    if (!_gone) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}

/// Holds a sheet's strokes ([SheetInkStrokes]) for the life of the paper
/// it stands over, handed to [builder] — the views that write them and the
/// screens that show them both under it, so the strokes are let go after
/// every one of them.
class SheetInkStrokesHold extends StatefulWidget {
  const SheetInkStrokesHold({super.key, required this.builder});

  final Widget Function(BuildContext context, SheetInkStrokes strokes)
  builder;

  @override
  State<SheetInkStrokesHold> createState() => _SheetInkStrokesHoldState();
}

class _SheetInkStrokesHoldState extends State<SheetInkStrokesHold> {
  final SheetInkStrokes _strokes = SheetInkStrokes();

  @override
  void dispose() {
    _strokes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _strokes);
}
