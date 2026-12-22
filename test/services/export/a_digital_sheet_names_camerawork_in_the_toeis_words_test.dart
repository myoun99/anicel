import 'dart:collection';
import 'dart:convert';

import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/import/import_warning.dart';
import 'package:anicel/src/models/inbetween_mark.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/services/export/digital_sheet_terms.dart';
import 'package:anicel/src/services/export/digital_sheet_spans.dart'
    show xdtsHyphen;
import 'package:anicel/src/services/export/tdts_builder.dart';
import 'package:anicel/src/services/export/xdts_builder.dart';
import 'package:flutter_test/flutter_test.dart';

/// Card our-xdts-reads-wrong-in-the-toei-timesheet-app (관제 2026-12-20, the
/// Toei digital timesheet itself): a camerawork it has no word for is drawn
/// as a fade-in's wedge, so 「PAN (A→B)」 and 「DF(強)」 were read as one — and
/// a null cell in the dialog column was printed as its own name. The XDTS
/// writes the program's word and nothing with it; the TDTS the word's place.
void main() {
  /// The frames one direction row holding [event] writes in a file's
  /// camerawork field, each with its values — none where it writes no field.
  ({Map<int, List<String>> xdts, Map<int, List<String>> tdts}) writtenOf(
    InstructionEvent? event, {
    CameraInstructionSet? vocabulary,
    int start = 2,
  }) {
    final defById = (vocabulary ?? CameraInstructionSet.standard).defById;
    final cut = Cut(
      id: const CutId('terms'),
      name: '1',
      duration: 12,
      canvasSize: const CanvasSize(width: 64, height: 36),
      layers: [
        Layer(
          id: const LayerId('se'),
          name: 'S1',
          kind: LayerKind.se,
          frames: const [],
          timeline: const {},
        ),
        Layer(
          id: const LayerId('cam'),
          name: 'CAM',
          kind: LayerKind.instruction,
          frames: const [],
          timeline: const {},
          instructions: SplayTreeMap.of({start: ?event}),
        ),
      ],
    );

    Map<int, List<String>> cameraworkOf(Map<String, dynamic> table) => {
      for (final field in (table['fields'] as List).cast<Map>())
        if (field['fieldId'] == xdtsFieldCamerawork)
          for (final track in (field['tracks'] as List).cast<Map>())
            for (final frame in (track['frames'] as List).cast<Map>())
              frame['frame'] as int:
                  (((frame['data'] as List).single as Map)['values'] as List)
                      .cast<String>(),
    };

    Map<String, dynamic> tableIn(Object? tables) =>
        (tables! as List).single as Map<String, dynamic>;
    final xdts = buildXdtsContent(
      cut: cut,
      half: XdtsSheetHalf.genga,
      cutLabel: cut.name,
      unnamedMark: InbetweenMark.one,
      instructionDefById: defById,
      strengthWords: (strength) => switch (strength) {
        InstructionStrength.weak => '弱',
        InstructionStrength.medium => '中',
        InstructionStrength.strong => '強',
      },
    );
    final table = tableIn(
      (jsonDecode(xdts.substring(xdts.indexOf('\n') + 1))
          as Map<String, dynamic>)['timeTables'],
    );
    // Whatever the row holds, the file names it.
    expect((table['timeTableHeaders'] as List).last, {
      'fieldId': xdtsFieldCamerawork,
      'names': ['CAM'],
    });
    // The empty SE row writes no dialog, not a null cell in one.
    expect([
      for (final field in (table['fields'] as List).cast<Map>())
        field['fieldId'],
    ], isNot(contains(xdtsFieldDialog)));
    return (
      xdts: cameraworkOf(table),
      tdts: cameraworkOf(
        tableIn(
          tdtsTimeSheet(
            cut: cut,
            cutLabel: cut.name,
            unnamedMark: InbetweenMark.one,
            instructionDefById: defById,
          )['timeTables'],
        ),
      ),
    );
  }

  /// What a span of [event] writes on its first frame: the XDTS's values,
  /// and the TDTS's one — null where it writes none.
  (String, String?) headOf(
    InstructionEvent event, {
    CameraInstructionSet? vocabulary,
  }) {
    final (:xdts, :tdts) = writtenOf(event, vocabulary: vocabulary);
    return (xdts[2]!.join('|'), tdts[2]?.single);
  }

  test('every standard term is the Toei\'s own word, and its place in the '
      'program\'s list — one no strength was picked for, and S.I, is none of '
      'them', () {
    expect(
      {
        for (final def in CameraInstructionSet.standard.defs)
          def.id: headOf(InstructionEvent(instructionId: def.id, length: 2)),
      },
      {
        'fix': ('FIX', '48'),
        'pan': ('PAN', '12'),
        'sl': ('SL', '22'),
        'follow': ('FOLLOW', '16'),
        'tu': ('TU', '8'),
        'tb': ('TB', '9'),
        'qtu': ('Q TU', '53'),
        'qtb': ('Q TB', '54'),
        'fi': ('FI', '0'),
        'fo': ('FO', '1'),
        'wi': ('WI', '2'),
        'wo': ('WO', '3'),
        'ol': ('OL', '4'),
        'wipe': ('Wipe', '60'),
        'si': ('S.I', null),
        'df': ('DF', null),
        'fog': ('FOG', null),
        'blur': ('Blur', null),
      },
    );
  });

  test('an effect laid weak · medium · strong is its 1 · 2 · 3', () {
    (String, String?) laid(String id, InstructionStrength strength) => headOf(
      InstructionEvent(instructionId: id, length: 2, strength: strength),
    );
    expect(
      [
        for (final id in ['df', 'fog', 'blur'])
          for (final strength in InstructionStrength.values)
            laid(id, strength),
      ],
      [
        ('DF1', '39'),
        ('DF2', '40'),
        ('DF3', '41'),
        ('Fog1', '42'),
        ('Fog2', '43'),
        ('Fog3', '44'),
        ('Blur1', '65'),
        ('Blur2', '66'),
        ('Blur3', '67'),
      ],
    );
    expect(laid('si', InstructionStrength.strong), ('S.I(強)', null));
  });

  test('🎯the term stands alone: what the span writes beside it — its ends, '
      'its own text — is the next value\'s', () {
    expect(
      headOf(
        const InstructionEvent(
          instructionId: 'pan',
          length: 2,
          valueA: 'A',
          valueB: 'B',
        ),
      ),
      ('PAN|(A→B)', '12'),
    );
    expect(
      headOf(
        const InstructionEvent(
          instructionId: 'pan',
          length: 2,
          text: 'ゆっくり',
          valueB: 'B',
        ),
      ),
      ('PAN|ゆっくり (→B)', '12'),
    );
    expect(
      headOf(
        const InstructionEvent(instructionId: 'pan', length: 2, text: 'PAN'),
      ),
      ('PAN', '12'),
      reason: 'its own name written again says nothing more',
    );
  });

  test('a term the user added writes as itself — the Toei\'s where it is '
      'spelled as one', () {
    final vocabulary = CameraInstructionSet(
      defs: const [
        CameraInstructionDef(id: 'custom-1', name: 'ガタ', iconKey: 'x'),
        CameraInstructionDef(id: 'custom-2', name: 'DOLLY', iconKey: 'x'),
      ],
    );
    expect(
      headOf(
        const InstructionEvent(
          instructionId: 'custom-1',
          length: 2,
          valueA: '1',
          valueB: '2',
        ),
        vocabulary: vocabulary,
      ),
      ('ガタ|(1→2)', null),
    );
    expect(
      headOf(
        const InstructionEvent(instructionId: 'custom-2', length: 2),
        vocabulary: vocabulary,
      ),
      ('DOLLY', '19'),
    );
  });

  test('🎯a span is its value and its hyphens, with no null cell before it '
      'or after — and a row with none writes no track', () {
    final (:xdts, :tdts) = writtenOf(
      const InstructionEvent(instructionId: 'pan', length: 3),
    );
    expect(xdts, {
      2: ['PAN'],
      3: [xdtsHyphen],
      4: [xdtsHyphen],
    });
    expect(tdts.keys, xdts.keys);
    expect(writtenOf(null).xdts, isEmpty);
    expect(writtenOf(null).tdts, isEmpty);
  });

  // 🚨(관제 2026-12-20, the program itself) ↩️A DF with no strength came out
  // there as a nameless F.I, and nothing said so.
  test('🎯a name the Toei\'s program does not know is said of its cut, once '
      'each — and nothing of what it knows, or of a span past the sheet', () {
    Layer rowOf(String id, Map<int, InstructionEvent> spans) => Layer(
      id: LayerId(id),
      name: id,
      kind: LayerKind.instruction,
      frames: const [],
      timeline: const {},
      instructions: SplayTreeMap.of(spans),
    );

    final said = digitalSheetMissesOf(
      [
        rowOf('T', {
          0: const InstructionEvent(instructionId: 'ol', length: 2),
          4: const InstructionEvent(
            instructionId: null,
            length: 2,
            text: 'ワイプ風',
          ),
        }),
        rowOf('direction', {
          0: const InstructionEvent(instructionId: 'df', length: 1),
          1: const InstructionEvent(
            instructionId: 'df',
            length: 1,
            strength: InstructionStrength.weak,
          ),
          2: const InstructionEvent(instructionId: 'si', length: 1),
          3: const InstructionEvent(instructionId: 'si', length: 1),
          // Its own word is the program's; what is beside it the file holds.
          4: const InstructionEvent(
            instructionId: 'pan',
            length: 1,
            valueA: 'A',
            valueB: 'B',
          ),
          // A span with nothing written is nothing to read wrong.
          5: const InstructionEvent(instructionId: null, length: 1),
          12: const InstructionEvent(instructionId: 'fog', length: 1),
        }),
      ],
      duration: 12,
      says: xdtsMissesOf('12'),
      defById: CameraInstructionSet.standard.defById,
    );

    expect(
      said,
      unorderedEquals([
        xdtsTermToeiLacks('12', 'ワイプ風'),
        xdtsTermToeiHasByStrength('12', 'DF'),
        xdtsTermToeiLacks('12', 'S.I'),
      ]),
    );
  });

  test('the list counts as the program does, each word once', () {
    expect(digitalSheetTerms.toSet(), hasLength(digitalSheetTerms.length));
    // The four a sheet was saved with (관제 2026-12-19), and the samples' 69.
    expect(
      [for (final place in [12, 29, 34, 39, 69]) digitalSheetTerms[place]],
      ['PAN', 'BL K', 'Rack Focus', 'DF1', 'Bar'],
    );
  });
}
