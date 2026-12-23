import 'dart:convert';

import '../../models/camera_instruction.dart';
import '../../models/canvas_size.dart';
import '../../models/cut.dart';
import '../../models/exposure_instruction.dart' show StrengthWords;
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/import/import_warning.dart'
    show xdtsTermToeiHasByStrength, xdtsTermToeiLacks;
import '../../models/layer.dart';
import '../../models/project.dart' show defaultProjectCameraSize;
import '../../models/sheet_sources.dart';
import '../../models/timeline_coverage.dart';
import '../../models/timesheet_document.dart';
import '../../models/transition_geometry.dart';
import '../../models/xdts_sheet_half.dart';
import '../../models/xdts_viewer_notation.dart';
import '../dialogue_reader.dart';
import 'digital_sheet_camera_side.dart';
import 'digital_sheet_spans.dart';
import 'digital_sheet_terms.dart';

/// Builds an XDTS (exchange digital time sheet, OpenToonz/Toei) document
/// for one cut, straight from the unified timeline model.
///
/// Format (from OpenToonz `xdtsio`): the file opens with the identifier
/// line, then JSON — `header{cut,scene}`, one timeTable with `duration`,
/// `timeTableHeaders` (layer names per field) and `fields`, where a field
/// is `fieldId` + `tracks` and a track writes a value where one is written
/// — a cel track what the XDTS sheet reads off its column, held on
/// ([_cellTrackFrames]); a dialog's and a camerawork's at their first frame,
/// lasting in `SYMBOL_HYPHEN`, and where none is nothing
/// ([digitalSheetSpanFrames]). Field ids: CELL=0 (cels), DIALOG=3 (the
/// SE/serifu column), CAMERAWORK=5 (camera instructions).
const String xdtsFileIdentifier = 'exchangeDigitalTimeSheet Save Data';

const int xdtsFieldCell = 0;
const int xdtsFieldDialog = 3;
const int xdtsFieldCamerawork = 5;
const int xdtsVersion = 5;
const String xdtsNullCell = 'SYMBOL_NULL_CELL';
const String xdtsTick1 = 'SYMBOL_TICK_1';
const String xdtsTick2 = 'SYMBOL_TICK_2';

/// What a cel number's ring writes (I-185 — a key drawing 원화, mark 1's
/// circle; a reference 참고, mark 2's triangle), in both the spellings the
/// XDTS Viewer reads: an item of id 1 in the number's frame, which its
/// source calls the official one, and the number item's `options`, which
/// OpenToonz writes and reads (the viewer: 「PONOC customized format」),
/// with the file's [xdtsRingSubversion] beside them as OpenToonz writes it.
///
/// 🗣️I-185-Q2 (유저 2026-12-04 → `both`): 「둘 다」 — read from the viewer's
/// and OpenToonz's sources (opentoonz/xdts_viewer `xdtsio.h`,
/// opentoonz/opentoonz `xdtsio.cpp`); no CELSYS spec of it was found.
/// 🗣️I-185-Q3 (→ `marked-only`): a number no hand marked writes neither —
/// a plain number, the viewer's `FrameOption_None`, still a key drawing to
/// whoever reads it (「취급자체는 원화인데 동그라미 없는 번호 … 문제없음」).
const String xdtsCelMark1 = 'CEL_MARK_1';
const String xdtsCelMark2 = 'CEL_MARK_2';
const String xdtsOptionKeyframe = 'OPTION_KEYFRAME';
const String xdtsOptionReferenceframe = 'OPTION_REFERENCEFRAME';
const String xdtsRingSubversion = 'p1';

String buildXdtsContent({
  required Cut cut,

  /// Which of the cut's two files ([XdtsSheetHalf]).
  required XdtsSheetHalf half,
  /// The cut NUMBER as the sheet writes it — which is the cut's NAME, a
  /// free string the user owns ('39', '39A', '39B/40'). It used to be the
  /// cut's 1-based position, so reordering cuts silently renumbered every
  /// sheet that had already been exported.
  required String cutLabel,

  /// The mark a drawing with no cel number wears — the pick its host heard
  /// (`AppFrameGridSettings.unnamedMark`), as the printed sheet is handed it.
  required InbetweenMark unnamedMark,
  CameraInstructionDef? Function(String instructionId)? instructionDefById,

  /// The words a direction block's strength writes as after its name — the
  /// NOTATION language's, as its printed sheet's ([TimesheetDocument]).
  StrengthWords? strengthWords,

  /// The owning track's SE lanes (GLOBAL frame axis) and this cut's start
  /// on that axis. SE rows are track-owned now, so a sheet built from
  /// [cut.layers] alone writes an empty DIALOG column — the sounds live
  /// one level up and reach the sheet the print timesheet's way: windowed
  /// to the cut, spill-in synthesized, starts past the cut end clipped.
  List<Layer> trackSeLayers = const [],
  int cutStartFrame = 0,

  /// The track's transition spans (GLOBAL axis): the のりしろ an O.L
  /// arriving into the cut asks puts its own frame 0 — the cel tracks'
  /// first — that much before [cutStartFrame], and the DIALOG tracks count
  /// from there too (I-73-ol-sheet-columns).
  List<TransitionSpan> transitionSpans = const [],

  /// The track's transition row as it stands on this cut's own frames — the
  /// one its printed sheet has a column of — or null where that has none
  /// (D31, the row's own timesheet switch).
  Layer? transitionRow,

  /// The frame the project's camera looks through, the middle of which a
  /// camera's numbers turn about (`digitalSheetCameraworks`).
  CanvasSize cameraSize = defaultProjectCameraSize,
}) {
  // The SAME projection the print timesheet reads (the comment below the
  // parameter list has promised this all along).
  final sources = SheetSources.of(
    cut: cut,
    trackSeLayers: trackSeLayers,
    cutStartFrame: cutStartFrame,
    transitionSpans: transitionSpans,
  );
  // The rows the printed sheet DRAWS: its conte 尺 and the のりしろ an O.L
  // asks of either side (I-73-ol-xdts-duration — 저장 2026-10-20, by the
  // sheet's 「컷 엔드라인(OL여백이든 뭐든 총합적인 엔드라인)」). The XDTS
  // has no column to say O.L in, so it is handed every row drawn rather
  // than lose what is on the のりしろ. ↩️It ran the conte 尺, and a cut an
  // O.L arrives into — its own frame 0 that much before its conte — lost
  // its last のりしろ rows, the pictures and the sounds on them.
  final duration = sources.drawnFrameCount;
  final celLayers = xdtsCelLayersOf(half, sources);
  final seLayers = [for (final slot in sources.seLayers) slot.layer];
  final cameraworks = digitalSheetCameraworks(
    cut,
    cameraSize: cameraSize,
    transitions: transitionRow,
    directions: sources.instructionLayers,
    duration: duration,
    valuesOf: (event) =>
        _instructionValues(event, instructionDefById, strengthWords),
    written: (term) => term,
  );

  // 🚨THE CEL FIELD IS WRITTEN WITH NO ROW TO HOLD as well (I-161 ④,
  // 서피스 검증 2026-11-07): XDTS Viewer v1.3.0 finds it by its id and has
  // no sheet without it — a 動画 file of a cut with no CELL rows closed the
  // viewer as it opened, and so did its 原画 file, which opens its pair
  // (`getCellField` indexes `m_fields[-1]`, xdts_viewer mywindow.cpp). An
  // empty one draws the sheet's length with nothing in it. ↩️A field with
  // no row was left out (07-08), when one file held every row.
  final timeTableHeaders = <Map<String, dynamic>>[
    {
      'fieldId': xdtsFieldCell,
      'names': [for (final layer in celLayers) layer.name],
    },
    if (seLayers.isNotEmpty)
      {
        'fieldId': xdtsFieldDialog,
        'names': [for (final layer in seLayers) layer.name],
      },
    if (cameraworks.isNotEmpty)
      {
        'fieldId': xdtsFieldCamerawork,
        'names': [for (final track in cameraworks) track.name],
      },
  ];

  final celTracks = [
    for (final layer in celLayers)
      _cellTrackFrames(
        layer,
        duration: duration,
        playbackFrameCount: sources.playbackFrameCount,
        unnamedMark: unnamedMark,
      ),
  ];
  final fields = <Map<String, dynamic>>[
    {
      'fieldId': xdtsFieldCell,
      'tracks': [
        for (var track = 0; track < celTracks.length; track += 1)
          {'trackNo': track, 'frames': celTracks[track].frames},
      ],
    },
    ?digitalSheetField(xdtsFieldDialog, [
      for (final layer in seLayers)
        _dialogTrackFrames(layer, duration, unnamedMark),
    ]),
    ?digitalSheetField(xdtsFieldCamerawork, [
      for (final (name: _, :frames) in cameraworks)
        _framesWritten(frames),
    ]),
  ];

  final json = <String, dynamic>{
    // The cut's scene, as its timesheet prints it — 🗣️F-291-Q7 (유저
    // 2026-10-28): 「컷의 신을 쓴다」, empty where none is written.
    // ↩️It was always '1', a default nobody asked for (07-08).
    'header': {'cut': cutLabel, 'scene': cut.metadata.scene},
    'timeTables': [
      {
        'duration': duration,
        'name': cut.name,
        'timeTableHeaders': timeTableHeaders,
        'fields': fields,
      },
    ],
    'version': xdtsVersion,
    if (celTracks.any((track) => track.ringed))
      'subversion': xdtsRingSubversion,
  };

  return '$xdtsFileIdentifier\n'
      '${const JsonEncoder.withIndent('  ').convert(json)}\n';
}

/// The rows of [sources] [half]'s cel field holds: the ACTION block's for
/// the 原画 file, the CELL block's for the 動画 file.
List<Layer> xdtsCelLayersOf(XdtsSheetHalf half, SheetSources sources) =>
    switch (half) {
      XdtsSheetHalf.genga => sources.actionLayers,
      XdtsSheetHalf.douga => sources.cellLayers,
    };

Map<String, dynamic> _frameEntry(
  int frame,
  List<String> values, {
  InbetweenMark? ring,
}) => {
  'frame': frame,
  'data': [
    {
      'id': 0,
      'values': values,
      if (ring != null) 'options': [digitalSheetRingOption(ring)],
    },
    if (ring != null)
      {
        'id': 1,
        'values': [_xdtsCelMark(ring)],
      },
  ],
};

/// [ring] as the viewer's id-1 item spells it ([xdtsCelMark1]).
String _xdtsCelMark(InbetweenMark ring) => switch (ring) {
  InbetweenMark.one => xdtsCelMark1,
  InbetweenMark.two => xdtsCelMark2,
};

/// [ring] as a number item's option ([xdtsOptionKeyframe]) — the XDTS's
/// and the TDTS's alike (`tdts_builder.dart`).
String digitalSheetRingOption(InbetweenMark ring) => switch (ring) {
  InbetweenMark.one => xdtsOptionKeyframe,
  InbetweenMark.two => xdtsOptionReferenceframe,
};

/// Field [fieldId] of [tracks] (each row's frames, in the rows' order) —
/// the TDTS's every field and the XDTS's dialog and camerawork: only the
/// tracks that write a frame, each by its row's place; null when none does,
/// as the TDTS samples leave out a field and a track with nothing on them.
/// The headers name every row all the same.
Map<String, dynamic>? digitalSheetField(
  int fieldId,
  List<List<Map<String, dynamic>>> tracks,
) {
  final written = [
    for (var track = 0; track < tracks.length; track += 1)
      if (tracks[track].isNotEmpty) {'trackNo': track, 'frames': tracks[track]},
  ];
  return written.isEmpty ? null : {'fieldId': fieldId, 'tracks': written};
}

/// The XDTS's dialog and camerawork track: [spans]' frames
/// ([digitalSheetSpanFrames]) and nothing between them or after, as the TDTS
/// writes them and as the Toei digital timesheet writes an XDTS itself. An
/// empty row writes no track at all ([digitalSheetField]).
///
/// ↩️A `SYMBOL_NULL_CELL` opened each gap and closed the last span, on the
/// guess that a reader holds values forward. Neither program does — the
/// hyphens say how long a span is — and the Toei's printed the word in the
/// dialog column (관제 2026-12-20, both programs, card our-xdts-reads-wrong-
/// in-the-toei-timesheet-app). ⚠️A CEL's gap still starts with one: its
/// values are held on ([_cellTrackFrames]).
List<Map<String, dynamic>> _framesWritten(
  Iterable<DigitalSheetFrame> frames,
) => [
  for (final (:frame, :values) in frames) _frameEntry(frame, values),
];

/// A cel layer's track: the values the XDTS Viewer reads off its column,
/// each on the frame it is written on — a drawing's number or mark where it
/// starts, a breakdown mark where its block wears one, the null cell where
/// a run of nothing starts — held on between them (readers hold values
/// forward).
///
/// ⛔Read by the function the XDTS sheet draws the column by
/// ([xdtsViewerFramesOf]), off the cells it draws ([timesheetLayerCells],
/// the DATA cells the sheet's blocks print on an XDTS sheet —
/// `TimesheetDocument.fromCut`), so the file is what the sheet shows (유저
/// I-162 메모: 「보이는그대로 출력이 목표」). ↩️The file walked the drawing
/// blocks on its own and wrote each one's head alone: the breakdown marks
/// the sheet draws inside a block never reached it — a viewer drew the
/// block's line on through them (타임라인/콘티, I-162 2026-11-05) — and a
/// held cel's ghosts wrote its number again, one cel read as two (R26 #26).
///
/// A column held on to the sheet's end writes a null cell on the frame past
/// it, as Clip Studio and OpenToonz do: Harmony's import knows a cel's end by
/// the next one alone, and the last drawing was one frame long there. The
/// Toei's program and Clip Studio read the same sheet with it and without
/// (all four, 검증/메인PC 2026-12-22).
///
/// A number the hand ringed writes its ring beside it ([_frameEntry],
/// I-185); [ringed] says whether any did.
({List<Map<String, dynamic>> frames, bool ringed}) _cellTrackFrames(
  Layer layer, {
  required int duration,
  required int playbackFrameCount,
  required InbetweenMark unnamedMark,
}) {
  final column = digitalSheetCelColumn(
    layer,
    duration: duration,
    playbackFrameCount: playbackFrameCount,
    unnamedMark: unnamedMark,
  );
  return (
    frames: [
      for (final (:frame, :value, :ring) in column)
        _frameEntry(frame, [value], ring: ring),
      if (column.lastOrNull case final last? when last.value != xdtsNullCell)
        _frameEntry(duration, const [xdtsNullCell]),
    ],
    ringed: column.any((written) => written.ring != null),
  );
}

/// [row] short of what nobody put on its sheet: a drawing one frame long — not
/// one held on or repeated after it — with no name, no mark of a hand's on it
/// and nothing drawn on it ([holdsAPicture]).
///
/// 🗣️(판단 = 관제 2026-12-22) 「이름 없는 빈 그림 1프레임은 내보낼 때 중간
/// 표시로 적지 않는다 — 그림이 없는 이름 없는 셀에 한한다」: a new project's A
/// starts with one, and a sheet laid beside it and written out again had a
/// division mark on A's first frame (검증/서피스, ten of the studios' sheets).
Layer withoutUnsaidDrawings(
  Layer row, {
  required bool Function(FrameId cel) holdsAPicture,
}) {
  if (!row.kind.unnamedDrawingIsInbetween) {
    return row;
  }
  bool unsaid(TimelineDrawingBlock block) {
    final cel = row.frameById(block.frameId);
    return block.length == 1 &&
        !block.entry.ghost &&
        !(row.timeline[block.endIndexExclusive]?.ghost ?? false) &&
        cel != null &&
        cel.headMark == null &&
        celNumberOf(cel.name) == null &&
        !holdsAPicture(cel.id);
  }

  final said = {
    for (final block in drawingBlocks(row.timeline))
      if (!unsaid(block)) block.startIndex: block.entry,
  };
  return said.length == row.timeline.length
      ? row
      : row.copyWith(timeline: said);
}

/// A cel layer's column as a digital sheet file writes it — the XDTS's and
/// the TDTS's alike (`tdts_builder.dart`): each value on the frame it is
/// written on, as an XDTS cell value ([_xdtsValue]), with the ring the
/// sheet draws around a number ([TimesheetCell.ring]).
///
/// Drawings that stand past the sheet's end are written where they stand, and
/// where the last of them ends (판단 = 관제 2026-12-22, as the Toei's program
/// saves them): a cut made shorter keeps them on its timeline.
List<({int frame, String value, InbetweenMark? ring})> digitalSheetCelColumn(
  Layer layer, {
  required int duration,
  required int playbackFrameCount,
  required InbetweenMark unnamedMark,
}) {
  final end = drawingBlocks(layer.timeline).lastOrNull?.endIndexExclusive ?? 0;
  final rows = end > duration ? end + 1 : duration;
  final cells = timesheetLayerCells(
    layer: layer,
    rowCount: rows,
    playbackFrameCount: playbackFrameCount,
    unnamedMark: unnamedMark,
    dataSheet: true,
  );
  final frames = xdtsViewerFramesOf(cells, duration: rows);
  return [
    for (var frame = 0; frame < frames.length; frame += 1)
      if (frames[frame] case final value?)
        (
          frame: frame,
          value: _xdtsValue(value),
          // A number's cell, where the sheet draws its ring too.
          ring: value is String && frame < cells.length
              ? cells[frame].ring
              : null,
        ),
  ];
}

/// An SE layer's dialog track in the XDTS ([_framesWritten]).
List<Map<String, dynamic>> _dialogTrackFrames(
  Layer layer,
  int duration,
  InbetweenMark unnamedMark,
) => _framesWritten(
  digitalSheetSpanFrames(
    digitalSheetDialogSpans(
      layer,
      duration: duration,
      unnamedMark: unnamedMark,
    ),
    duration,
  ),
);

/// An SE layer's dialog spans as a digital sheet writes them — the XDTS's
/// and the TDTS's alike (`tdts_builder.dart`), the sheet's rows that start
/// before [duration]: each block's speaker — the name its accent box shows
/// ([Frame.seName]), empty where it has none — and its line as the printed
/// sheet writes it, in kana ([sheetDialogueOf], I-217), the two values
/// `xdtsio`'s spec gives a dialog's first frame (「enter the speaker name in
/// the first element, and the dialog's string in the second element」), as
/// the TDTS samples write them too. A block with no line writes its head
/// ([_drawingSpans]).
List<DigitalSheetSpan> digitalSheetDialogSpans(
  Layer layer, {
  required int duration,
  required InbetweenMark unnamedMark,
}) {
  DialogueReader.hold();
  final spans = _drawingSpans(
    layer,
    unnamedMark,
    (frame, head) => [
      frame.seName ?? '',
      switch (celNumberOf(frame.name)) {
        final line? => _xdtsValue(sheetDialogueOf(line, frame.seReading)),
        null => head,
      },
    ],
  ).takeWhile((span) => span.start < duration).toList();
  DialogueReader.letGo();
  return spans;
}

/// An SE layer's drawing blocks as spans: each drawing's head where its
/// block starts — what the printed sheet writes there ([drawingHeadOf]), as
/// an XDTS value ([_xdtsHead]) — laid into the field's values by
/// [valuesOf]; `?` for a drawing the layer does not hold.
///
/// ↩️It wrote `name ?? '${index + 1}'` (I-161, 2026-11-05): a number the
/// sheet never prints (R5-④ 「never an invented number」), a name of spaces
/// as spaces, a written name as its hidden text — the one head the sheet
/// and the cel export already asked here, spelled again.
Iterable<DigitalSheetSpan> _drawingSpans(
  Layer layer,
  InbetweenMark unnamedMark,
  List<String> Function(Frame frame, String head) valuesOf,
) {
  final framesById = {for (final frame in layer.frames) frame.id: frame};
  return drawingBlocks(layer.timeline).map((block) {
    final frame = framesById[block.frameId];
    return (
      start: block.startIndex,
      endExclusive: block.endIndexExclusive,
      values: frame == null
          ? const ['?']
          : valuesOf(
              frame,
              _xdtsHead(
                drawingHeadOf(
                  frame.name,
                  kind: layer.kind,
                  unnamedMark: unnamedMark,
                  headMark: frame.headMark,
                ),
              ),
            ),
    );
  });
}

/// A drawing's [head] as an XDTS cell value ([_xdtsValue]).
String _xdtsHead(DrawingHead head) => _xdtsValue(head.mark ?? head.word);

/// A value the viewer reads ([xdtsViewerFramesOf]) as an XDTS cell value:
/// a cel number as it is, the null cell as `SYMBOL_NULL_CELL`, and a mark
/// as the tick the format has for it. Mark 1 (○) is SYMBOL_TICK_1 and mark
/// 2 (●) SYMBOL_TICK_2 — the order `xdtsio`'s spec names them in (中割り記号
/// ○, 逆シート記号 ●) and the one the user checked against Toei's digital
/// sheet and Clip Studio (I-130, 2026-10-25). The XDTS viewer draws
/// TICK_1 as a small dot, not a ○; the file still writes each mark by its
/// shape — 🗣️I-161-Q9 (유저 2026-11-05): 「모양대로」 — and our sheet keeps
/// its own ○ ● (I-161-Q6).
String _xdtsValue(Object value) => switch (value) {
  final String number => number,
  InbetweenMark.one => xdtsTick1,
  InbetweenMark.two => xdtsTick2,
  _ => xdtsNullCell,
};

/// An instruction event's values: the Toei's word for it, alone
/// ([digitalSheetTermOf]), and what else it writes — its own text and its
/// A → B — beside it; where the Toei has no word for it, its writing as the
/// printed sheet writes it, its strength in [strengthWords]' words after it
/// (I-225-Q3). Null where it writes nothing.
///
/// Read of it: the first value, by the Toei's timesheet (as a term), Clip
/// Studio and the XDTS Viewer (as text) alike. The second neither of the
/// first two shows or minds (관제 2026-12-20) and the viewer passes over
/// (`XdtsFrameDataItem::getFrameData`) — it is there because 「일단
/// 데이터로서 내보낼수있는건 다 내보내고싶음」 (🗣️I-161-Q3). ⚠️It is the
/// place of a camera's X, so a track that writes a camera's six numbers has
/// no room for it.
/// ↩️The ends followed the name in one value, 「PAN (A→B)」.
List<String>? _instructionValues(
  InstructionEvent event,
  CameraInstructionDef? Function(String instructionId)? defById,
  StrengthWords? strengthWords,
) {
  final def = event.defIn(defById);
  final term = digitalSheetTermOf(event, event.displayLabel(def));
  final written =
      term ?? event.displayLabel(def, strengthWords: strengthWords);
  final values = [
    if (written.isNotEmpty) written,
    digitalSheetWritingBeside(event, term),
  ].where((value) => value.isNotEmpty).toList();
  return values.isEmpty ? null : values;
}

/// What the Toei's program does not read by its name of an XDTS of the cut
/// [cut], which holds it as the printed sheet writes it
/// ([_instructionValues]): that program draws a word it does not know as a
/// fade. What stands beside a term is no miss — the file holds that too.
///
/// 🚨(관제 2026-12-20, the program itself) ↩️A DF with no strength came out
/// there as a nameless F.I, and nothing said so. The word stays: Clip Studio
/// writes it out.
DigitalSheetMisses xdtsMissesOf(String cut) => (
  unknown: (term) => xdtsTermToeiLacks(cut, term),
  byStrength: (term) => xdtsTermToeiHasByStrength(cut, term),
  beside: null,
);
