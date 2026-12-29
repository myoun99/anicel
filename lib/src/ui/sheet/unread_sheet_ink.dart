import 'package:flutter/material.dart';

import '../../models/brush_frame_key.dart';
import '../../services/cache_invalidation_executor.dart';
import '../canvas/unread_cels_pill.dart';
import '../dialogs/unread_cel_window.dart';
import '../editor_session_manager.dart';
import 'sheet_ink_controller.dart';

/// Whether an edit of [key]'s ink on [ink]'s [plane] may begin — the
/// canvas's own question ([anEditMayBegin]), asked by every way ink comes to
/// a sheet as it begins: a stroke, a shape, a photo dropped.
///
/// ↩️A sheet asked nothing till 2026-12-27: a stroke over handwriting that
/// would not read was refused as it landed, and went with no word (card
/// sheet-and-viewer-writing-that-would-not-read-is-not-read-again).
bool aSheetEditMayBegin<P>(
  BuildContext context, {
  required EditorSessionManager session,
  required SheetInkController<P> ink,
  required P plane,
  required BrushFrameKey key,
  CacheInvalidationSink? cacheInvalidationSink,
}) => anEditMayBegin(
  context,
  ink.coordinatorFor(plane),
  [key],
  cacheInvalidationSink: cacheInvalidationSink,
  history: session.historyManager,
  projectFile: session.projectFile.path,
  celsNamed: session.unreadPictures.namesOf,
);

/// The ink a sheet shows, for its warning ([UnreadInkWarning]): which of the
/// cels it [shows] would not read is [ink]'s to say. [turned] is what says
/// the sheet shows another cut's, where its panel is not built again for
/// that; null where it is.
typedef SheetInkShownNow = ({
  EditorSessionManager session,
  SheetInkController<Object?> ink,
  Iterable<BrushFrameKey> Function() shows,
  Listenable? turned,
});

/// 「읽지 못한 그림 n」 of a panel's sheet, in the canvas's words and at the
/// canvas's place ([UnreadPicturesPill], `BrushCanvasPanel.warning`) —
/// nothing while all of it reads.
///
/// Held by the panel's State, so its [pill] is one widget for as long as the
/// panel stands: the panel keeps its furniture while its warning is the same
/// one. What the sheet shows comes by [show], as the panel is built.
final class UnreadInkWarning {
  final ValueNotifier<SheetInkShownNow?> _shown = ValueNotifier(null);

  late final Widget pill = ValueListenableBuilder<SheetInkShownNow?>(
    valueListenable: _shown,
    builder: (context, shown, _) => shown == null
        ? const SizedBox.shrink()
        : ListenableBuilder(
            listenable: Listenable.merge([shown.ink, shown.turned]),
            builder: (context, _) {
              final cels = shown.ink.unreadOf(shown.shows);
              return UnreadPicturesPill(
                session: shown.session,
                cels: cels,
                misses: () => shown.ink.missesOf(cels),
              );
            },
          ),
  );

  /// The sheet as it is built now — null for one with no ink.
  void show(SheetInkShownNow? shown) => _shown.value = shown;

  void dispose() => _shown.dispose();
}
