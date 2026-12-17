import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/project_scratch_folder.dart';
import '../helpers/source_ledger.dart';

/// 🚨★★★A PICTURE BUILT FRESH IS A PLACE A TEXT CAN FALL (R9-rest).
///
/// A cel's texts live in its picture's own value (유저 2026-10-06: 「셀의
/// 그림이랑 정확히 동일. 복사/링크도 같이감」), and every surface DERIVED from
/// one hands them on by construction — `putTiles`, `putMaterializedTiles`,
/// `withRebuiltTiles`, `withTexts`. The one way to lose them is to build a
/// surface FRESH from another's parts: `BitmapSurface(canvasSize: …, tiles:
/// old.tiles)` compiles, draws the same drawing, and has silently deleted
/// every letter on the cel.
///
/// ⛔A behaviour test cannot hold this — it passes for every cel a fixture
/// happens to hold, which is a cel without texts. So the places that build a
/// surface fresh are a LEDGER: each is named here with the reason it may —
/// it starts a picture that has no text yet, or it puts the texts back
/// itself. A new one turns this red and asks its author the question.
///
/// A sheet's PHOTOS live in the same value (I-97) and fall the same way, so
/// the places that put the texts back put the photos back too — and where
/// a file's picture lies (F-374-Q8, `laidBounds`): a picture rebuilt
/// without it refuses its own tiles past the wall, and one whose file lay
/// inside the wall shows nothing amiss until a resize or a move cuts it.
void main() {
  /// Every file under `lib/` that builds a surface fresh, how many times,
  /// and why each may. ⚠️The model's own file is not here: its derivations
  /// are what `a_picture_carries_its_texts_test` measures one by one.
  const ledger = <String, ({int count, String why})>{
    'lib/src/services/bitmap_surface_geometry.dart': (
      count: 4,
      why:
          'a resize and a move build their result fresh — each passes '
          '`texts: _textsMoved(…)`, `photos: _photosMoved(…)` and '
          '`laidBounds: laid`; the '
          'fourth is the ONE wrapping of a text\'s plate as a surface of '
          'its own (`celTextPlateSurface`), so its pixels take the passes '
          'and reads a drawing\'s take',
    ),
    'lib/src/services/undo_surface_snapshot.dart': (
      count: 1,
      why:
          'a snapshot is put back together from the tiles it kept in ONE '
          'place (`_pictureOf`) — the drawing\'s as its tiles, each text it '
          'pinned with the plate tiles kept for it (`texts: [`), the '
          'photos it pinned (`photos: _photos`) and where a file lies '
          '(`laidBounds: _laidBounds`); what it parks is that same picture '
          'of the tiles it owns',
    ),
    'lib/src/services/persistence/brush_drawing_binary_codec.dart': (
      count: 1,
      why:
          'a saved cel is read back — tiles, `texts:`, `photos:` and '
          '`laidBounds:`',
    ),
    'lib/src/services/brush_frame_display_cache_service.dart': (
      count: 2,
      why: 'a blank stand-in for a cel with nothing to show',
    ),
    'lib/src/ui/playback/stacked_frame_picture.dart': (
      count: 1,
      why:
          'the row a cel number is written on, standing bare where its '
          'cel has nothing drawn (F-481) — as the plan\'s does',
    ),
    'lib/src/services/brush_frame_edit_session_store.dart': (
      count: 1,
      why: 'a session that has not been seeded from its cel yet',
    ),
    'lib/src/services/canvas_selection_paint_clip.dart': (
      count: 1,
      why: 'a scratch surface a stroke\'s coverage is laid on and read from',
    ),
    'lib/src/services/commands/swap_layer_reference_command.dart': (
      count: 1,
      why: 'the 「nothing was here」 an undo puts back for a cel that had none',
    ),
    'lib/src/services/commands/leave_sync_command.dart': (
      count: 1,
      why: 'the empty picture that takes a copied sheet\'s ink away again',
    ),
    'lib/src/services/commands/link_group_parts.dart': (
      count: 1,
      why: 'the empty picture that takes a forked cel away again',
    ),
    'lib/src/services/import/clip_vector_raster.dart': (
      count: 1,
      why:
          'a scratch surface a CLIP STUDIO vector layer\'s strokes are laid '
          'on and read from — its pixels go on as a decoded picture\'s do',
    ),
    'lib/src/services/import/raster_cel_import.dart': (
      count: 3,
      why:
          'the cel of a picture imported from an image that puts nothing on '
          'it (`nothingLaid`) — what it does put is adopted as its tiles '
          'are (`laidCelSurface`); a reference\'s cel a door moves where '
          'none of it lands (`layCelRegion`) — no brush reaches a reference '
          'row, so it holds no texts or photos; and the cel a decoding '
          'door\'s tiles begin as (`bakeCelTiles` — a .clip vector layer\'s)',
    ),
    'lib/src/ui/canvas/canvas_selection_layer.dart': (
      count: 1,
      why: 'a scratch surface the selection\'s outline is stamped on',
    ),
    'lib/src/ui/brush/brush_stroke_preview_cache.dart': (
      count: 1,
      why:
          'the empty surface a brush\'s swatch is laid on and read from '
          '(`bakeBrushStrokeSample`) — no cel\'s, and its pixels go on as '
          'an image the list draws',
    ),
    'lib/src/ui/brush/canvas_panel/canvas_panel_text.dart': (
      count: 1,
      why:
          'the texts above the one in hand, handed in (`texts: above`) on '
          'a blank of its cel\'s grid — what floats over it while a hand '
          'carries it (F-344)',
    ),
    'lib/src/ui/session/clip_import_door.dart': (
      count: 1,
      why:
          'a CLIP STUDIO text layer\'s cel begins as its texts, handed in '
          '(`texts: texts`) — it has no drawing of its own (F-370-Q3)',
    ),
    'lib/src/ui/session/frame_clipboard.dart': (
      count: 1,
      why:
          'a block the copy found blank hangs in a synced row\'s cel as a '
          'picture with nothing on it, and a cut or a delete there leaves '
          'one — the picture is taken whole, no text to keep '
          '(F-545 · H101)',
    ),
    'lib/src/ui/timeline/merge_layer_rows.dart': (
      count: 1,
      why:
          'a bake whose frame holds no ink lays a cel with nothing on it, '
          'as `layCelPicture` does of a picture that lands nowhere — the '
          'texts it was drawn of are pixels of that frame, and none show',
    ),
    'lib/src/native/engine_letters.dart': (
      count: 1,
      why:
          'a cel number\'s plate begins as the engine\'s raster of its '
          'letters on the row\'s paper — no text of a cel, and laid whole '
          'where its letters stand (`laidBounds: laid`)',
    ),
  };

  /// The places that put the texts, the photos and where a file lies back
  /// themselves, and how many times each says so.
  const carriers = <String, ({int texts, int photos, int laid})>{
    // The fourth text is a picture put behind a nearer wall (I-109): it
    // derives (`copyWith`), so its photos and where its file lies come
    // with it, and only its letters are cut and handed back. The fifth is
    // what of it the wall crossed (`wallCrossingsOf`), the same way.
    'lib/src/services/bitmap_surface_geometry.dart': (
      texts: 5,
      photos: 3,
      laid: 3,
    ),
    'lib/src/services/undo_surface_snapshot.dart': (
      texts: 1,
      photos: 1,
      laid: 1,
    ),
    // Read back from an entry, written into one, and laid on a worker for
    // the main isolate to adopt (`layCelEntry`, card
    // `cel-thaw-holds-the-ui-thread`). A photo has no tile to lay, so the
    // worker hands its list on as it came — and the laid cel's record type
    // will not let it be left out. Where a file lies is four numbers, and
    // goes the photos' way — once more where an entry is made of a
    // picture's parts, the same parts a worker reads a hot cel's blocks by
    // (`_partsOf`). ↩️The texts counted one fewer until format 29: the read
    // asked the stream's version first (`texts: version < 3 ? …`), which
    // hid it from this count.
    'lib/src/services/persistence/brush_drawing_binary_codec.dart': (
      texts: 4,
      photos: 2,
      laid: 6,
    ),
  };

  const model = 'lib/src/models/bitmap_surface.dart';

  // The constructor called by its own name: not a derivation through the
  // private one (`._`), and not a function whose name ends in the word.
  final fresh = RegExp(r'(?<![A-Za-z0-9_.])BitmapSurface\(');

  /// How many times [source] builds a surface fresh, comments apart.
  int freshIn(String source) {
    var count = 0;
    for (final line in source.split('\n')) {
      if (!line.trimLeft().startsWith('//')) {
        count += fresh.allMatches(line).length;
      }
    }
    return count;
  }

  Map<String, int> freshUnder(String root) => {
    for (final file in dartFilesUnder(root))
      if (freshIn(file.readAsStringSync()) case final count when count > 0)
        file.path.replaceAll(r'\', '/'): count,
  };

  test('every place under lib/ that builds a picture fresh is in the '
      'ledger, as many times as it is written there', () {
    final found = freshUnder('lib')..remove(model);

    expectCountsMatchLedger(
      found,
      {for (final entry in ledger.entries) entry.key: entry.value.count},
      grew:
          'a surface built fresh carries NO texts and NO photos unless it is '
          'handed them. '
          'If the new one is made from another picture\'s tiles, derive it '
          'instead (`putTiles`, `withRebuiltTiles`, `withTexts`) or pass '
          '`texts:`; if it really starts a picture, name it in the ledger '
          'with the reason',
      paidOff:
          'these build fewer pictures fresh than the ledger says — lower '
          'the count, or take the line out',
    );
    expect(found.values.fold<int>(0, (sum, count) => sum + count), 25);
  });

  test('the places that rebuild a picture from its parts hand the texts, '
      'the photos and where a file lies back', () {
    for (final entry in carriers.entries) {
      final source = File(entry.key).readAsStringSync();
      int handedBack(String field) =>
          '$field: _'.allMatches(source).length +
          '$field: ['.allMatches(source).length;

      expect(
        handedBack('texts'),
        entry.value.texts,
        reason:
            '${entry.key} puts a picture back together from its tiles — '
            'every one of those is where its texts come back too',
      );
      expect(
        handedBack('photos'),
        entry.value.photos,
        reason: '${entry.key}: and where its photos come back (I-97)',
      );
      // Nothing to build of it — four numbers — so every hand-back is one.
      expect(
        'laidBounds: '.allMatches(source).length,
        entry.value.laid,
        reason:
            '${entry.key}: and where a file lies on it comes back '
            '(F-374-Q8)',
      );
      expect(ledger.containsKey(entry.key), isTrue, reason: 'fixture');
    }
  });

  test('🚨the scan sees a fresh picture when there is one', () {
    final planted = Directory.systemTemp.createTempSync('anicel-fresh');
    deleteAfterSessionEnds(planted);
    File('${planted.path}/a_verb.dart').writeAsStringSync(
      'BitmapSurface copyOf(BitmapSurface old) {\n'
      '  // BitmapSurface(canvasSize: …) would drop the texts\n'
      '  final derived = old.withTexts(const []);\n'
      '  final private = BitmapSurface._derived();\n'
      '  final named = translateBitmapSurface(old);\n'
      '  return BitmapSurface(canvasSize: old.canvasSize, tiles: old.tiles);\n'
      '}\n',
    );
    File('${planted.path}/clean.dart').writeAsStringSync(
      'BitmapSurface same(BitmapSurface old) => old.putTiles(const []);\n',
    );

    expect(freshUnder(planted.path), {
      '${planted.path.replaceAll(r'\', '/')}/a_verb.dart': 1,
    });
  });
}
