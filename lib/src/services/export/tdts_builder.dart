import 'dart:convert';

import '../../models/camera_instruction.dart';
import '../../models/cut.dart';
import '../../models/layer.dart';
import '../../models/sheet_sources.dart';
import '../../models/inbetween_mark.dart';
import '../../models/transition_geometry.dart';
import 'xdts_builder.dart';

/// Builds a TDTS (Toei Digital Time Sheet) file: ONE file holding a cut's
/// sheet — or a 겸용 group's, a sheet a cut ([tdtsFileContent]) — each with
/// its two blocks — the ACTION block's rows (원화) in field 0 and the CELL
/// block's (동화) in field 4 — and its dialog (3) and camerawork (5), where
/// an XDTS is two files, each block's (`xdts_builder.dart`).
///
/// 🗣️I-161-Q12 (유저 2026-11-07): 「TDTS 를 더한다」. 🔎The shape is the
/// 66 sheets of the user's own production (card a-timesheet-exports-as-tdts,
/// counted 2026-11-07 and 12-18 — keys and numbers only): the identifier
/// line, then JSON — `timeSheets[{free, header, timeTables}]` and `version`
/// 11; a table's `timeTableHeaders` name fields 0 to 5, its `fields` hold
/// tracks of `frames`, each frame's one `data` item `{fontColorId, id,
/// values}`; a value is written where it changes and held on, as the XDTS's
/// cel field is, in the same symbols (`SYMBOL_TICK_1` · `_2` ·
/// `SYMBOL_NULL_CELL`) — the column both write ([digitalSheetCelColumn]).
///
/// 🗣️a-timesheet-exports-as-tdts-Q1 (유저 2026-12-18, other): 「이 폴더에
/// 타임시트안에 tdts샘플 넣어놧음. 이거바탕으로 재현. 겸용컷도 있으니까
/// 참고될거임」 — nine sheets of real cuts (Drive `reference/formats/tdts`,
/// read by a local probe, never copied — shapes only), which write what the
/// 66 had not: a dialog and its line lasting in hyphens ([_dialogTrack]), a
/// camerawork's number ([tdtsCameraworkNumbers]), a ringed number's option,
/// the ACTION block's books ([_booksOf]) and a 겸용 group's cuts as sheets
/// of one file. ↩️The dialog and camerawork fields were named and left
/// empty, and no ring or book was written: the 66 had none.
const String tdtsFileIdentifier = 'toeiDigitalTimeSheet Save Data';
const int tdtsVersion = 11;
const int tdtsFieldAction = 0;
const int tdtsFieldCell = 4;
const int tdtsFieldDialog = 3;
const int tdtsFieldCamerawork = 5;

/// The rows a sample's head and foot dummies run — every sample's 24.
const int tdtsDummyKomas = 24;

/// The work slip's columns — a fixed form of seven in every sample,
/// however many rows the sheet names.
const int tdtsWorkSlipColumns = 7;

/// The sheet's font colours as every sample writes them.
const List<List<int>> tdtsFontColors = [
  [0, 0, 0],
  [224, 0, 0],
  [32, 128, 32],
  [32, 32, 192],
  [192, 32, 192],
  [255, 128, 32],
];

/// The number the TDTS's camerawork field writes for each standard term
/// ([CameraInstructionSet.standard], by its id — never renamed), its place
/// in the TDTS's list of camerawork.
///
/// 🔎The list is no vendor's: remaping's `lib_TDTS.js`
/// (kiyo-nekomataya/remaping, `TDTS.SectionItemTable`, counted from 0) —
/// no other source names one (SehataKuro/xdts: 「no basis」 for it). The
/// nine samples bear it out where their handwriting says the term: 4 over
/// an O.L's 「A,B,BG1 → A',B',BG2」, 12 over a PAN's stops A to E.
///
/// 🗣️a-timesheet-exports-as-tdts-Q2 (유저 2026-12-18 → c): 「tdts는 to_ai
/// 폴더에 넣어놧는데 그거로 단계 유추하고, 기본 c방식으로」 — only the terms
/// the list names as they are. The effects it names by level (DF1~3 ·
/// Fog1~3 · Blur1~3) were to be read off the samples: none of the nine
/// writes one (their camerawork is 69 · 4 · 12 · 1 alone, and their
/// handwriting names no level — card, 12-18), so those, S.I and a term the
/// user added are not written.
const Map<String, int> tdtsCameraworkNumbers = {
  'fi': 0,
  'fo': 1,
  'wi': 2,
  'wo': 3,
  'ol': 4,
  'tu': 8,
  'tb': 9,
  'pan': 12,
  'follow': 16,
  'sl': 22,
  'fix': 48,
  'qtu': 53,
  'qtb': 54,
  'wipe': 60,
};

/// A TDTS file of [timeSheets] ([tdtsTimeSheet]) — a cut's one, or a 겸용
/// group's, one a cut in track order: the samples' 겸용 cuts are one file
/// of a sheet each (`12-57.tdts` holds 12's and 57's), as the export holds
/// a group one cut (`celGroupCutName`, 유저 2026-09-09: 「겸용컷은 하나라는
/// 느낌이야」).
String tdtsFileContent(List<Map<String, dynamic>> timeSheets) {
  final json = {'timeSheets': timeSheets, 'version': tdtsVersion};
  return '$tdtsFileIdentifier\n'
      '${const JsonEncoder.withIndent('    ').convert(json)}\n';
}

/// One cut's sheet of a TDTS file ([tdtsFileContent]).
Map<String, dynamic> tdtsTimeSheet({
  required Cut cut,

  /// The cut NUMBER as the sheet writes it — the cut's NAME, as the XDTS's.
  required String cutLabel,

  /// The project's episode, as its printed sheet's header writes it.
  String episode = '',

  /// The mark a drawing with no cel number wears (as the XDTS's).
  required InbetweenMark unnamedMark,

  /// Whether a book's tag leaves out a row name the book before it wrote —
  /// the format's 「북 이름 생략」, as its printed sheet's
  /// (`TimesheetInfo.sheetBookNamesShortened`).
  bool bookNamesShortened = true,

  /// The owning track's SE lanes (GLOBAL axis), this cut's start on it and
  /// its transition spans — the projection the printed sheet and the XDTS
  /// read ([SheetSources]).
  List<Layer> trackSeLayers = const [],
  int cutStartFrame = 0,
  List<TransitionSpan> transitionSpans = const [],
}) {
  final sources = SheetSources.of(
    cut: cut,
    trackSeLayers: trackSeLayers,
    cutStartFrame: cutStartFrame,
    transitionSpans: transitionSpans,
  );
  // Every row the printed sheet draws, as the XDTS's duration.
  final duration = sources.drawnFrameCount;
  List<Map<String, dynamic>> celTrackOf(Layer layer) => [
    for (final (:frame, :value, :ring) in digitalSheetCelColumn(
      layer,
      duration: duration,
      playbackFrameCount: sources.playbackFrameCount,
      unnamedMark: unnamedMark,
    ))
      _frame(frame, [value], ring: ring),
  ];
  final seLayers = [for (final slot in sources.seLayers) slot.layer];
  final books = _booksOf(sources, shortened: bookNamesShortened);
  final fields = [
    for (final (fieldId, tracks) in [
      (tdtsFieldAction, [
        for (final layer in sources.actionLayers) celTrackOf(layer),
      ]),
      (tdtsFieldDialog, [
        for (final layer in seLayers)
          _dialogTrack(layer, duration, unnamedMark),
      ]),
      (tdtsFieldCell, [
        for (final layer in sources.cellLayers) celTrackOf(layer),
      ]),
      (tdtsFieldCamerawork, [
        for (final layer in sources.instructionLayers)
          _cameraworkTrack(layer, duration),
      ]),
    ])
      ?_field(fieldId, tracks),
  ];
  List<String> namesOf(List<Layer> layers) => [
    for (final layer in layers) layer.name,
  ];

  return {
    'free': <Object>[],
    'header': {
      'cut': cutLabel,
      'episode': episode,
      'scene': cut.metadata.scene,
      'showHeadDummy': false,
      'timeTableFontColors': tdtsFontColors,
      'workSlip': _emptyWorkSlip(),
    },
    'timeTables': [
      {
        if (books.isNotEmpty)
          'books': [
            {'fieldId': tdtsFieldAction, 'tracks': books},
          ],
        'color': 0,
        'direction': '',
        'duration': duration,
        'fields': fields,
        'footDummykomas': tdtsDummyKomas,
        'headDummykomas': tdtsDummyKomas,
        'name': cut.name,
        'operatorName': '',
        'timeTableHeaders': [
          {
            'fieldId': tdtsFieldAction,
            'names': namesOf(sources.actionLayers),
          },
          {'fieldId': 1, 'names': <String>[]},
          {'fieldId': 2, 'names': <String>[]},
          {'fieldId': tdtsFieldDialog, 'names': namesOf(seLayers)},
          {'fieldId': tdtsFieldCell, 'names': namesOf(sources.cellLayers)},
          {
            'fieldId': tdtsFieldCamerawork,
            'names': namesOf(sources.instructionLayers),
          },
        ],
      },
    ],
  };
}

/// A frame of a TDTS track: its one data item, and a ringed number's ring
/// as its option, the XDTS's spelling ([digitalSheetRingOption]) — the
/// samples write `OPTION_KEYFRAME` (I-185's mark 1); mark 2's
/// `OPTION_REFERENCEFRAME` none of them rings.
Map<String, dynamic> _frame(
  int frame,
  List<String> values, {
  InbetweenMark? ring,
}) => {
  'data': [
    {
      'fontColorId': 0,
      'id': 0,
      'values': values,
      if (ring != null) 'options': [digitalSheetRingOption(ring)],
    },
  ],
  'frame': frame,
};

/// Field [fieldId] of [tracks] (each row's frames, in the rows' order) —
/// only the tracks that write a frame, each by its row's place; null when
/// none does, as the samples leave out a field and a track with nothing on
/// them.
Map<String, dynamic>? _field(
  int fieldId,
  List<List<Map<String, dynamic>>> tracks,
) {
  final written = [
    for (var track = 0; track < tracks.length; track += 1)
      if (tracks[track].isNotEmpty) {'frames': tracks[track], 'trackNo': track},
  ];
  return written.isEmpty ? null : {'fieldId': fieldId, 'tracks': written};
}

/// An SE layer's dialog track: the XDTS's spans of it
/// ([digitalSheetDialogSpans]) — speaker and line, lasting in hyphens —
/// with no null cell between them or after: the samples write none there.
List<Map<String, dynamic>> _dialogTrack(
  Layer layer,
  int duration,
  InbetweenMark unnamedMark,
) => [
  for (final (:frame, :values) in digitalSheetSpanFrames(
    digitalSheetDialogSpans(
      layer,
      duration: duration,
      unnamedMark: unnamedMark,
    ),
    duration,
  ))
    _frame(frame, values),
];

/// An instruction row's camerawork track: each span's term as its number
/// ([tdtsCameraworkNumbers]) where it starts, lasting in hyphens, and no
/// null cell, as the dialog's ([_dialogTrack]). What the span writes beside
/// its term — its text, its A → B — has no place there: the samples hand
/// those to a memo, a picture of handwriting.
List<Map<String, dynamic>> _cameraworkTrack(Layer layer, int duration) => [
  for (final (:frame, :values) in digitalSheetSpanFrames(
    digitalSheetInstructionSpans(layer, (event) {
      final number = tdtsCameraworkNumbers[event.instructionId];
      return number == null ? null : ['$number'];
    }),
    duration,
  ))
    _frame(frame, values),
];

/// The ACTION block's books as the samples' `books` track them: each
/// boundary's tag ([SheetSources.actionBookTags]) at the cel column it
/// stands before — `trackNo` 2 over a sheet of two columns is the one over
/// the last, as ours is.
List<Map<String, dynamic>> _booksOf(
  SheetSources sources, {
  required bool shortened,
}) => [
  for (final (:boundary, :label) in sources.actionBookTags(
    shortened: shortened,
  ))
    {
      'texts': [label],
      'trackNo': boundary,
    },
];

/// The 作業伝票 as a fresh sheet holds it — every sample's shape: three
/// processes and two works of [tdtsWorkSlipColumns] tracks, all blank.
Map<String, dynamic> _emptyWorkSlip() => {
  'memo': '',
  'processes': [
    for (var process = 0; process < 3; process += 1)
      {
        'assistant': '',
        'chief': '',
        'director': '',
        'free': '',
        'freeRole': '',
      },
  ],
  'works': [
    for (var work = 0; work < 2; work += 1)
      {
        'enable': false,
        'tracks': [
          for (var track = 0; track < tdtsWorkSlipColumns; track += 1)
            {'artist': '', 'numberOfSheets': 0},
        ],
      },
  ],
};
