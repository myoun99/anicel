import 'dart:convert';

import '../../models/camera_instruction.dart';
import '../../models/canvas_size.dart';
import '../../models/cut.dart';
import '../../models/import/import_warning.dart'
    show
        ImportWarning,
        tdtsHasNoSuchTerm,
        tdtsHasNoWritingBeside,
        tdtsHasTermByStrength;
import '../../models/layer.dart';
import '../../models/project.dart' show defaultProjectCameraSize;
import '../../models/sheet_sources.dart';
import '../../models/timesheet_document.dart' show sheetArtistMark;
import '../../models/inbetween_mark.dart';
import '../../models/transition_geometry.dart';
import 'digital_sheet_camera_side.dart';
import 'digital_sheet_columns.dart';
import 'digital_sheet_spans.dart';
import 'digital_sheet_terms.dart';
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
/// camerawork's number ([digitalSheetTerms]), a ringed number's option,
/// the ACTION block's books ([_booksOf]) and a 겸용 group's cuts as sheets
/// of one file. ↩️The dialog and camerawork fields were named and left
/// empty, and no ring or book was written: the 66 had none.
const String tdtsFileIdentifier = 'toeiDigitalTimeSheet Save Data';
const int tdtsVersion = 11;
const int tdtsFieldAction = 0;
const int tdtsFieldCell = 4;
const int tdtsFieldDialog = 3;
const int tdtsFieldCamerawork = 5;

/// The columns a fresh sheet names, as the Toei's program writes one it
/// made itself (관제 2026-12-20, counted in its own file): a sheet of ours
/// has them all, a row in each or none (`digital_sheet_columns.dart`).
const List<String> tdtsActionColumns = ['A', 'B', 'C', 'D', 'E', 'F', 'G'];
const List<String> tdtsCellColumns = ['a', 'b', 'c', 'd', 'e', 'f', 'g'];
const List<String> tdtsDialogColumns = ['S1', 'S2'];
const List<String> tdtsCameraworkColumns = ['1', '2'];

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

/// [timeSheets] with the tab of each — its one table — called [tab], or by
/// its cut's name, as it is built ([tdtsTimeSheet]), where that is empty.
///
/// 🗣️I-231-Q1 (유저 2026-12-20): 「탭이름은 고른라벨. LO연출 이런식으로
/// 문제없음」 — of a tab put into a file handed over, and of a file of its
/// own alike (판단 = 관제 2026-12-20: the samples call a sheet's tabs so).
/// ↩️A file of its own called it by its cut whatever the label.
List<Map<String, dynamic>> tdtsSheetsCalled(
  String tab,
  List<Map<String, dynamic>> timeSheets,
) => [
  for (final sheet in timeSheets)
    {
      ...sheet,
      if (tab.isNotEmpty)
        'timeTables': [
          for (final table in sheet['timeTables'] as List)
            {...table as Map<String, dynamic>, 'name': tab},
        ],
    },
];

/// One cut's sheet of a TDTS file ([tdtsFileContent]).
Map<String, dynamic> tdtsTimeSheet({
  required Cut cut,

  /// The cut NUMBER as the sheet writes it — the cut's NAME, as the XDTS's.
  required String cutLabel,

  /// The work's episode and its title, as the printed sheet's header writes
  /// each: the sheet has one box for the two ([_episodeBox]).
  String episode = '',
  String title = '',

  /// The mark a drawing with no cel number wears (as the XDTS's).
  required InbetweenMark unnamedMark,

  /// The project's camera vocabulary, by a term's id (as the XDTS's).
  CameraInstructionDef? Function(String instructionId)? instructionDefById,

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

  /// The track's transition row on this cut, and the frame its camera
  /// looks through (as the XDTS's).
  Layer? transitionRow,
  CanvasSize cameraSize = defaultProjectCameraSize,

  /// Told what of the sheet the file has no place for ([_tdtsMissesOf]).
  void Function(Iterable<ImportWarning> leftOut)? onLeftOut,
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
  List<DigitalSheetColumn<Layer>> celsOf(
    List<Layer> layers,
    List<String> letters,
  ) => digitalSheetCelColumns(
    layers,
    nameOf: (layer) => layer.name,
    letters: letters,
  );
  final actions = celsOf(sources.actionLayers, tdtsActionColumns);
  final cells = celsOf(sources.cellLayers, tdtsCellColumns);
  final dialogs = digitalSheetColumnsAtLeast(
    [for (final slot in sources.seLayers) slot.layer],
    nameOf: (layer) => layer.name,
    names: tdtsDialogColumns,
  );
  final cameraworks = digitalSheetColumnsAtLeast(
    digitalSheetCameraworks(
      cut,
      cameraSize: cameraSize,
      transitions: transitionRow,
      directions: sources.instructionLayers,
      duration: duration,
      valuesOf: (event) => _placeOf(event, instructionDefById),
      written: _written,
    ),
    nameOf: (track) => track.name,
    names: tdtsCameraworkColumns,
  );
  onLeftOut?.call(
    digitalSheetMissesOf(
      [?transitionRow, ...sources.instructionLayers],
      duration: duration,
      defById: instructionDefById,
      says: _tdtsMissesOf(cutLabel),
    ),
  );
  final books = _booksOf(sources, actions, shortened: bookNamesShortened);
  final fields = [
    ?_fieldOf(tdtsFieldAction, actions, celTrackOf),
    ?_fieldOf(
      tdtsFieldDialog,
      dialogs,
      (layer) => _dialogTrack(layer, duration, unnamedMark),
    ),
    ?_fieldOf(tdtsFieldCell, cells, celTrackOf),
    ?_fieldOf(
      tdtsFieldCamerawork,
      cameraworks,
      (track) => _track(track.frames),
    ),
  ];

  return {
    'free': <Object>[],
    'header': {
      'cut': cutLabel,
      'episode': _episodeBox(episode, title),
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
        // What is typed on the sheet: the cut's memos. The samples write it on
        // every sheet (🔎a probe of their keys and lengths, 2026-12-20).
        'direction': cut.metadata.writtenMemo,
        'duration': duration,
        'fields': fields,
        'footDummykomas': tdtsDummyKomas,
        'headDummykomas': tdtsDummyKomas,
        'name': cut.name,
        // Who the printed sheet's 作業者 box says (F-731, 유저 2026-12-20:
        // 「결과적으로 시트에 작업자로 표시되는 칸의 글자가 들어가야함」).
        'operatorName': cut.metadata.staffNameFor(sheetArtistMark),
        'timeTableHeaders': [
          _headerOf(tdtsFieldAction, actions),
          {'fieldId': 1, 'names': <String>[]},
          {'fieldId': 2, 'names': <String>[]},
          _headerOf(tdtsFieldDialog, dialogs),
          _headerOf(tdtsFieldCell, cells),
          _headerOf(tdtsFieldCamerawork, cameraworks),
        ],
      },
    ],
  };
}

/// What the sheet's one box of the episode and the subtitle writes.
///
/// 🗣️F-731 (유저 2026-12-20): 「tdts의 화수/서브타이틀칸엔 화수랑 타이틀을
/// 붙여서 쓰게하고」. ↩️The episode alone was written.
String _episodeBox(String episode, String title) => [
  for (final word in [episode, title])
    if (word.isNotEmpty) word,
].join(' ');

/// What names field [fieldId]'s [columns].
Map<String, dynamic> _headerOf<T>(
  int fieldId,
  List<DigitalSheetColumn<T>> columns,
) => {
  'fieldId': fieldId,
  'names': [for (final column in columns) column.name],
};

/// Field [fieldId] of [columns], each with the frames [trackOf] writes of
/// its row ([digitalSheetField]): a column with no row has a name alone.
Map<String, dynamic>? _fieldOf<T>(
  int fieldId,
  List<DigitalSheetColumn<T>> columns,
  List<Map<String, dynamic>> Function(T row) trackOf,
) => digitalSheetField(fieldId, [
  for (final (name: _, :row) in columns)
    if (row == null) const [] else trackOf(row),
]);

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

/// An SE layer's dialog track: the XDTS's spans of it
/// ([digitalSheetDialogSpans]) — speaker and line, lasting in hyphens —
/// with no null cell between them or after: the samples write none there.
List<Map<String, dynamic>> _dialogTrack(
  Layer layer,
  int duration,
  InbetweenMark unnamedMark,
) => _track(
  digitalSheetSpanFrames(
    digitalSheetDialogSpans(
      layer,
      duration: duration,
      unnamedMark: unnamedMark,
    ),
    duration,
  ),
);

/// A dialog or camerawork track's [frames] as the TDTS writes them.
List<Map<String, dynamic>> _track(Iterable<DigitalSheetFrame> frames) => [
  for (final (:frame, :values) in frames) _frame(frame, values),
];

/// What [event] writes on its first frame: its term ([digitalSheetTermOf])
/// by its place in the list. One of no term there is not written — the
/// place is a number's. What it writes beside its term — its text, its
/// A → B — has none either: the samples hand those to a memo, a picture of
/// handwriting.
List<String>? _placeOf(
  InstructionEvent event,
  CameraInstructionDef? Function(String instructionId)? defById,
) {
  final term = digitalSheetTermOf(
    event,
    event.displayLabel(event.defIn(defById)),
  );
  return term == null ? null : [_written(term)];
}

/// What a TDTS of the cut [cut] has no place for: the terms [_placeOf]
/// writes nothing of, and the writing beside the rest.
///
/// 🚨(관제 2026-12-20) A DF with no strength was on the XDTS and on paper, in
/// no TDTS, and nothing said so.
DigitalSheetMisses _tdtsMissesOf(String cut) => (
  unknown: (term) => tdtsHasNoSuchTerm(cut, term),
  byStrength: (term) => tdtsHasTermByStrength(cut, term),
  beside: tdtsHasNoWritingBeside(cut),
);

/// [term] as the TDTS writes one: its place in [digitalSheetTerms].
String _written(String term) => '${digitalSheetTerms.indexOf(term)}';

/// The ACTION block's books as the samples' `books` track them: each
/// boundary's tag ([SheetSources.actionBookTags]) at the cel column it
/// stands before among [columns] — `trackNo` 2 over a sheet of two columns
/// is the one over the last, as ours is.
List<Map<String, dynamic>> _booksOf(
  SheetSources sources,
  List<DigitalSheetColumn<Layer>> columns, {
  required bool shortened,
}) => [
  for (final (:boundary, :label) in sources.actionBookTags(
    shortened: shortened,
  ))
    {
      'texts': [label],
      'trackNo': digitalSheetColumnAt(columns, boundary),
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
