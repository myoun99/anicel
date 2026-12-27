import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart'
    show conteInkRowKey;
import 'package:anicel/src/models/timesheet_ink_keys.dart'
    show timesheetInkPageKey;
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/app_clipboard.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/pill_row_clipboard.dart';

/// Card a-copy-of-a-drawing-whose-data-changed-is-told-nowhere (검증/서피스
/// 2026-12-27): 「보여 주고 알린다」 (유저 2026-12-25,
/// a-torn-picture-in-the-project-file-stops-every-save-Q1) is of the
/// picture, so it goes where a copy takes the picture — into another cut or
/// another project, by whichever board.
///
/// ↩️What was told of a pasted cel was asked of the key its source would
/// have where it landed: a cel pasted anywhere but on its own row was told
/// of nothing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppClipboard clipboard;
  setUp(() => clipboard = AppClipboard());

  EditorSessionManager open() {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
      appClipboard: clipboard,
    );
    addTearDown(session.dispose);
    return session;
  }

  BrushFrameStore celsOf(EditorSessionManager session) =>
      session.renderCaches.brushFrameStore;

  /// The cels of [session] that show a drawing.
  Set<BrushFrameKey> drawnIn(EditorSessionManager session) => {
    for (final track in session.repository.requireProject().tracks)
      for (final cut in track.cuts) ...celsOf(session).celKeysOfCut(cut.id),
  };

  /// A project whose one drawing is [notAsSaved].
  EditorSessionManager withADrawing({required bool notAsSaved}) {
    final session = open();
    drawOnCurrentFrame(session);
    final cel = drawnIn(session).single;
    if (notAsSaved) {
      celsOf(session).tellNotAsSaved(cel);
    }
    return session;
  }

  final boards =
      <
        ({
          String what,
          void Function(EditorSessionManager from) copy,
          void Function(EditorSessionManager into) paste,
        })
      >[
        (
          what: 'a cel',
          copy: (from) => from.copyFrameAtCurrentFrame(),
          paste: (into) => into.pasteIndependentFrameAtCurrentFrame(),
        ),
        (what: 'a row', copy: copyRowsWithThePill, paste: pasteWithThePill),
        (
          what: 'a cut',
          copy: (from) => StoryboardToolbarPanelContext(from).copyFrame(),
          paste: (into) =>
              StoryboardToolbarPanelContext(into).pasteIndependentFrame(),
        ),
      ];

  for (final (:what, :copy, :paste) in boards) {
    for (final notAsSaved in [true, false]) {
      final told = notAsSaved ? 'is told of' : 'is told of nowhere';
      test('$what pasted into another project $told', () {
        final from = withADrawing(notAsSaved: notAsSaved);
        final into = open();
        copy(from);

        paste(into);

        final pasted = drawnIn(into).single;
        expect(celsOf(into).isNotAsSaved(pasted), notAsSaved);
      });

      test('$what pasted into another cut $told', () {
        final session = withADrawing(notAsSaved: notAsSaved);
        final source = drawnIn(session).single;
        copy(session);
        session.cutVerbs.createCut();

        paste(session);

        final pasted = drawnIn(session).difference({source}).single;
        expect(celsOf(session).isNotAsSaved(pasted), notAsSaved);
        expect(celsOf(session).isNotAsSaved(source), notAsSaved);
      });
    }
  }

  test('what was told as it was copied is what the copy is told of, whatever '
      'is made of its source since', () {
    final from = withADrawing(notAsSaved: true);
    final into = open();
    from.copyFrameAtCurrentFrame();
    celsOf(from).settleAsItIs(drawnIn(from).single);

    into.pasteIndependentFrameAtCurrentFrame();

    expect(celsOf(into).isNotAsSaved(drawnIn(into).single), isTrue);
  });

  test('🚨a cut\'s handwriting goes by the door every picture does: told of '
      'the same, and its tiles told that a copy has them', () {
    final from = withADrawing(notAsSaved: false);
    final cut = from.requireActiveCut;
    final size = cut.canvasSize;
    final caches = from.renderCaches;
    caches.conteInkRowStore
      ..storeBakedSurface(
        conteInkRowKey(cut.id, 'ink'),
        aCelOfManyColours(size, 1),
      )
      ..tellNotAsSaved(conteInkRowKey(cut.id, 'ink'));
    caches.timesheetInkStore
      ..storeBakedSurface(
        timesheetInkPageKey(cut.id, 0),
        aCelOfManyColours(size, 2),
      )
      ..tellNotAsSaved(timesheetInkPageKey(cut.id, 0));
    final into = open();
    StoryboardToolbarPanelContext(from).copyFrame();

    StoryboardToolbarPanelContext(into).pasteIndependentFrame();

    final landed = into.requireActiveCut;
    for (final (store, key) in [
      (into.renderCaches.conteInkRowStore, conteInkRowKey(landed.id, 'ink')),
      (into.renderCaches.timesheetInkStore, timesheetInkPageKey(landed.id, 0)),
    ]) {
      expect(store.isNotAsSaved(key), isTrue);
      expect(
        store.bakedSurfaceOrNull(key)!.tiles.values.map((it) => it.isCopied),
        everyElement(isTrue),
      );
    }
  });
}
