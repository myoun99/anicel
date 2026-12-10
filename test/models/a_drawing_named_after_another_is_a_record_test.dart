import 'dart:convert';

import 'package:anicel/src/core/read_each_once.dart';
import 'package:anicel/src/models/export_overrides.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:flutter_test/flutter_test.dart';

/// A drawing named after something else — a mirror, a movie cel, a span's
/// cel, a folder band's cell, a box or a page of ink — is a record of what
/// it is named after (유저 2026-12-03, card
/// a-drawing-is-three-objects-on-the-dart-heap -Q2 「가족을 값 레코드로」),
/// not a string joining it that its readers cut back apart.
void main() {
  const row = LayerId('a-row');
  const other = LayerId('b-row');

  test('every family spells itself back, through a file\'s JSON and '
      'through the spelling a cel\'s name joins', () {
    final counted = FrameId.minted();
    final ids = [
      counted,
      const FrameId('a-name'),
      FrameId.mirror(under: row, base: counted),
      FrameId.mirror(
        under: row,
        base: FrameId.mirror(under: other, base: const FrameId('a-name')),
      ),
      FrameId.movieCel(held: counted, elapsed: 12),
      FrameId.movieCel(
        held: FrameId.mirror(under: row, base: counted),
        elapsed: 0,
      ),
      FrameId.span(row: row, start: 3, step: 2),
      FrameId.band(folder: row, start: 5),
      FrameId.envelopeBox('box-1'),
      FrameId.sheetPage(4),
    ];
    for (final id in ids) {
      expect(FrameId.read(id.spelling), id, reason: '$id');
      final json = jsonDecode(jsonEncode(id.toJson())) as Map<String, dynamic>;
      expect(FrameId.fromJson(json), id, reason: '$id');
    }
  });

  test('two families never equal, though their fields are alike', () {
    final alike = [
      const FrameId('3'),
      FrameId.envelopeBox('3'),
      FrameId.sheetPage(3),
      FrameId.span(row: row, start: 3, step: 1),
      FrameId.band(folder: row, start: 3),
      FrameId.mirror(under: row, base: const FrameId('3')),
      FrameId.movieCel(held: const FrameId('3'), elapsed: 3),
    ];
    for (final (i, a) in alike.indexed) {
      for (final b in alike.skip(i + 1)) {
        expect(a, isNot(b), reason: '$a · $b');
        expect(a.spelling, isNot(b.spelling), reason: '$a · $b');
      }
    }
  });

  test('a family\'s reader answers its own family only', () {
    final counted = FrameId.minted();
    final cel = FrameId.movieCel(held: counted, elapsed: 12);

    expect(cel.movieCel, (held: counted, elapsed: 12));
    expect(FrameId.mirror(under: row, base: counted).mirror, (
      mirrorUnder: row,
      base: counted,
    ));
    expect(FrameId.envelopeBox('box-1').envelopeBox, 'box-1');
    expect(FrameId.sheetPage(4).sheetPage, 4);
    expect(cel.mirror, isNull, reason: 'a movie cel of a drawing');
    for (final none in [
      counted,
      const FrameId('box-1'),
      FrameId.span(row: row, start: 4, step: 1),
    ]) {
      expect(none.mirror, isNull, reason: '$none');
      expect(none.movieCel, isNull, reason: '$none');
      expect(none.envelopeBox, isNull, reason: '$none');
      expect(none.sheetPage, isNull, reason: '$none');
    }
  });

  test('what a cut\'s export keeps of a drawing of a family goes through '
      'the file\'s JSON and comes back as it was', () {
    final span = (row: row, cel: FrameId.span(row: row, start: 0, step: 1));
    final mirror = (
      row: other,
      cel: FrameId.mirror(under: other, base: FrameId.minted()),
    );
    final delta = ExportCelsCutDelta(
      skippedCels: {span},
      cameraOver: {mirror},
      directionOver: {(cel: mirror, direction: span)},
    );
    final read = ExportCelsCutDelta.fromJson(
      jsonDecode(jsonEncode(delta.toJson())) as Map<String, dynamic>,
    );

    expect(read.skippedCels, {span});
    expect(read.cameraOver, {mirror});
    expect(read.directionOver, {(cel: mirror, direction: span)});
  });

  test('⛔a name spelled the way a family once was is only a name — the '
      'older spellings are not read (v41 raised the floor)', () {
    for (final older in [
      'attach-mirror-a-row-ui-frame-1',
      'ui-frame-1@m12',
      'envelope-cut-1-box-1',
      'sheet-page-cut-1-p4',
      'a-row-span-3',
    ]) {
      final read = FrameId.read(older);
      expect(read, FrameId(older));
      expect(read.movieCel, isNull);
      expect(read.envelopeBox, isNull);
      expect(read.sheetPage, isNull);
    }
  });

  test('a spelling missing a field or its field mark, or of no family '
      'letter, is refused', () {
    for (final broken in [
      '\u0001m\u001fa-row',
      // No field mark after the family's letter — of a family known or not.
      '\u0001m-a-row\u001f1',
      '\u0001zx',
      '\u0001s\u001fa-row\u001f3',
      '\u0001p\u001fnot-a-page',
      '\u0001',
    ]) {
      expect(
        () => FrameId.read(broken),
        throwsFormatException,
        reason: broken.replaceAll('\u0001', '^A').replaceAll('\u001f', '|'),
      );
    }
  });

  test('🎯a spelling of a family this build has no word for — a newer '
      'Anicel\'s — is the drawing\'s name, spelled back as it came', () {
    // ↩️🗣️It was refused, and the whole file with it, till what a build
    // cannot read stayed as the file wrote it (유저 12-10, card
    // files-open-across-versions-from-the-public-release -Q3).
    const newer = '\u0001z\u001fx\u001f7';
    final read = FrameId.read(newer);

    expect(read, const FrameId(newer));
    expect(read.spelling, newer);
    expect(FrameId.read(read.jsonValue), read);
    expect(FrameId.fromJson(jsonDecode(jsonEncode(read.toJson()))), read);
    expect(read.movieCel, isNull);
    expect(read.envelopeBox, isNull);
    expect(read.sheetPage, isNull);
  });

  // ⚠️Identity is asked here of what the heap holds, under the JIT tests run
  // in; nothing in lib/ asks a record its identity
  // (a_record_is_never_asked_its_identity_test).
  test('one read holds one record for each equal family it meets, as one '
      'string for each equal name', () {
    final families = [
      FrameId.mirror(under: row, base: const FrameId('a-name')),
      FrameId.movieCel(held: const FrameId('a-name'), elapsed: 3),
      FrameId.span(row: row, start: 2, step: 1),
      FrameId.band(folder: row, start: 2),
      FrameId.envelopeBox('a-box'),
      FrameId.sheetPage(1),
    ];
    for (final family in families) {
      final (first, again) = OneRead().reading(
        () => (FrameId.read(family.spelling), FrameId.read(family.spelling)),
      );
      expect(again, family);
      expect(identical(first.value, again.value), isTrue, reason: '$family');
    }
  });
}
