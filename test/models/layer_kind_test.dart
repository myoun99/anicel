import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_kind.dart';

void main() {
  group('LayerKind', () {
    test('serializes stable strings', () {
      expect(LayerKind.animation.toJson(), 'animation');
      expect(LayerKind.storyboard.toJson(), 'storyboard');
      expect(LayerKind.se.toJson(), 'se');
      expect(LayerKind.camera.toJson(), 'camera');
    });

    test('deserializes stable strings', () {
      expect(LayerKind.fromJson('animation'), LayerKind.animation);
      expect(LayerKind.fromJson('storyboard'), LayerKind.storyboard);
      expect(LayerKind.fromJson('image'), LayerKind.image);
      expect(LayerKind.fromJson('se'), LayerKind.se);
      expect(LayerKind.fromJson('camera'), LayerKind.camera);
    });

    test('a word no kind owns is none of them — the unread kind\'s own '
        'empty word among them, for a file never names that one', () {
      // ↩️🗣️It was refused, and the whole file with it, till a row of a
      // kind this build has no word for stayed as a warning row (유저 12-10,
      // card files-open-across-versions-from-the-public-release -Q3 ·
      // a_row_of_a_kind_unread_stays_as_written_test.dart).
      expect(LayerKind.fromJson('panel'), isNull);
      expect(LayerKind.fromJson(0), isNull);
      expect(LayerKind.fromJson(null), isNull);
      expect(LayerKind.fromJson(LayerKind.unread.jsonValue), isNull);
      expect(LayerKind.known, isNot(contains(LayerKind.unread)));
      expect(LayerKind.known.length, LayerKind.values.length - 1);
    });

    test('the COVERING kinds (storyboard, image) are the gapless ones, and '
        'the only ones that refuse repeat regions (design E)', () {
      for (final kind in [LayerKind.storyboard, LayerKind.image]) {
        expect(kind.coversWithoutGaps, isTrue, reason: '$kind');
        expect(kind.acceptsRepeatRegions, isFalse, reason: '$kind');
      }

      expect(LayerKind.animation.coversWithoutGaps, isFalse);
      expect(LayerKind.animation.acceptsRepeatRegions, isTrue);

      // Rows that hold no drawings at all take no repeat regions either —
      // the predicate answers for every kind, not just the two it names.
      for (final kind in [LayerKind.camera, LayerKind.folder]) {
        expect(kind.acceptsRepeatRegions, isFalse, reason: '$kind');
      }
    });

    test('the IMAGE row: one cel by definition, no timesheet column, an '
        'attach-base drawing cel that still takes the brush at kind level',
        () {
      expect(LayerKind.image.holdsSingleCel, isTrue);
      expect(LayerKind.image.isDrawingCel, isTrue);
      expect(LayerKind.image.acceptsBrushInput, isTrue);
      expect(LayerKind.image.exportsCels, isTrue);
      for (final kind in LayerKind.values) {
        if (kind != LayerKind.image) {
          expect(kind.holdsSingleCel, isFalse, reason: '$kind');
        }
      }
    });

    _theCapabilityTable();
  });
}

/// 🚨THE TABLE, COLUMN BY COLUMN.
///
/// COMPLETENESS is not a test: the capabilities are REQUIRED named
/// parameters, so a kind that fails to answer one is a compile error — the
/// same protection the twenty-six exhaustive switches gave and the reason
/// the table has that shape (audit round 8, 2026-09-07).
///
/// What a test still has to catch is a WRONG column. Each entry below names
/// the kinds that answer TRUE, and every other kind must answer false — so
/// flipping one cell in `layer_kind.dart` turns exactly one case red, and
/// the case says which capability and which kind.
///
/// ⛔The three columns that match today are listed three times ON PURPOSE.
/// `composites`, `hasPictureOpacity` and `hasLayerEffects` hold the same
/// trues, and R27 #16 is the standing proof that a shared answer is not a
/// shared question: whoever splits them later changes ONE list here.
void _theCapabilityTable() {
  void column(
    String capability,
    bool Function(LayerKind kind) read,
    Set<LayerKind> trueFor,
  ) {
    test('$capability answers ${trueFor.length} kinds true', () {
      for (final kind in LayerKind.values) {
        expect(
          read(kind),
          trueFor.contains(kind),
          reason: '$capability / ${kind.name}',
        );
      }
    });
  }

  // ---- declared columns (required constructor parameters) ----------------
  column('holdsDrawings', (kind) => kind.holdsDrawings, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.se,
  });
  column('isDrawingCel', (kind) => kind.isDrawingCel, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.instruction,
  });
  column('acceptsBrushInput', (kind) => kind.acceptsBrushInput, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.instruction,
  });
  column('coversWithoutGaps', (kind) => kind.coversWithoutGaps, {
    LayerKind.storyboard,
    LayerKind.image,
  });
  column('holdsSingleCel', (kind) => kind.holdsSingleCel, {LayerKind.image});
  column('groupsLayers', (kind) => kind.groupsLayers, {LayerKind.folder});
  column('filtersBelow', (kind) => kind.filtersBelow, {LayerKind.adjustment});
  column('composites', (kind) => kind.composites, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.se,
    LayerKind.instruction,
    LayerKind.folder,
    LayerKind.adjustment,
  });
  column('hasPictureOpacity', (kind) => kind.hasPictureOpacity, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.se,
    LayerKind.instruction,
    LayerKind.folder,
    LayerKind.adjustment,
  });
  column('hasLayerTransform', (kind) => kind.hasLayerTransform, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.se,
    LayerKind.instruction,
    LayerKind.folder,
  });
  column('hasTransformFxSwitch', (kind) => kind.hasTransformFxSwitch, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.se,
    LayerKind.instruction,
    LayerKind.folder,
    LayerKind.camera,
  });
  column('hasLayerEffects', (kind) => kind.hasLayerEffects, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.se,
    LayerKind.instruction,
    LayerKind.folder,
    LayerKind.adjustment,
  });
  column('carriesInstructions', (kind) => kind.carriesInstructions, {
    LayerKind.instruction,
    LayerKind.transition,
  });
  column('exportsCels', (kind) => kind.exportsCels, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.instruction,
  });
  // 🗣️F-555-Q1 (유저 2026-11-04): 「완전 글로벌인 se행만」.
  column('isTrackOwned', (kind) => kind.isTrackOwned, {
    LayerKind.se,
    LayerKind.transition,
  });
  column('isSingletonPerCut', (kind) => kind.isSingletonPerCut, {
    LayerKind.storyboard,
    LayerKind.camera,
  });
  column('isClipboardCopyable', (kind) => kind.isClipboardCopyable, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.instruction,
  });
  column('isTrackFixture', (kind) => kind.isTrackFixture, {
    LayerKind.transition,
  });
  column('reordersInCut', (kind) => kind.reordersInCut, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.se,
    LayerKind.instruction,
    LayerKind.folder,
    LayerKind.adjustment,
  });
  // F-115: every kind but SE — an SE entry's name is its dialogue, and the
  // same line may repeat on a sheet.
  column('celNameIsIdentity', (kind) => kind.celNameIsIdentity, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.folder,
    LayerKind.instruction,
    LayerKind.transition,
    LayerKind.camera,
    LayerKind.adjustment,
  });
  // I-18 targets-Q1 (유저): 「애니메이션 · 콘티 + 이미지 행」 — the rows 자동
  // 이름 지정 numbers.
  column('numbersItsDrawings', (kind) => kind.numbersItsDrawings, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
  });
  // F-288 (picture rows) · I-92-Q3 a (a folder) · F-471 (유저: 「se행,
  // 디렉션행은 아래 레이어 클리핑 버튼/기능 삭제」).
  column('takesClipping', (kind) => kind.takesClipping, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.folder,
  });

  // ---- derived columns ---------------------------------------------------
  // Each of these is a composition the file states as a law of its own, and
  // its own test pins the derivation; the lists here pin the RESULT, so a
  // wrong cell in a declared column above cannot pass unnoticed here.
  column('paintsArtwork', (kind) => kind.paintsArtwork, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.se,
    LayerKind.instruction,
  });
  // 🗣️F-744 (유저 2026-12-22): 「글로벌아닌이상 링크되야하고」.
  column('linksIntoLinkedCut', (kind) => kind.linksIntoLinkedCut, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.instruction,
    LayerKind.folder,
    LayerKind.camera,
    LayerKind.adjustment,
  });
  column('mirrorsEffects', (kind) => kind.mirrorsEffects, {
    LayerKind.adjustment,
  });
  column('bandIsInstructionsOnly', (kind) => kind.bandIsInstructionsOnly, {
    LayerKind.transition,
  });
  column('takesAuthoredCels', (kind) => kind.takesAuthoredCels, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.se,
    LayerKind.instruction,
  });
  column('isFixed', (kind) => kind.isFixed, {
    LayerKind.folder,
    LayerKind.camera,
    LayerKind.adjustment,
    LayerKind.unread,
  });
  column('acceptsRepeatRegions', (kind) => kind.acceptsRepeatRegions, {
    LayerKind.animation,
    LayerKind.se,
  });
  // 🗣️-Q4 (12-10): an unread row is only deleted; a track's fixture has no
  // row verbs of its own.
  column('takesANewName', (kind) => kind.takesANewName, {
    LayerKind.animation,
    LayerKind.storyboard,
    LayerKind.image,
    LayerKind.se,
    LayerKind.instruction,
    LayerKind.camera,
    LayerKind.folder,
    LayerKind.adjustment,
  });
  column('unnamedCelIsTheLayer', (kind) => kind.unnamedCelIsTheLayer, {
    LayerKind.image,
  });
}
