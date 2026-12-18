import 'dart:convert';

import '../../models/cut.dart';
import '../../models/layer.dart';
import '../../models/sheet_sources.dart';
import '../../models/inbetween_mark.dart';
import '../../models/transition_geometry.dart';
import 'xdts_builder.dart';

/// Builds a TDTS (Toei Digital Time Sheet) document for one cut: ONE file
/// holding its sheet's two blocks — the ACTION block's rows (원화) in field
/// 0 and the CELL block's (동화) in field 4 — where an XDTS is two files,
/// each block's (`xdts_builder.dart`).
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
/// ⚠️The dialog (3) and camerawork (5) fields are named and left empty: no
/// sample writes a dialog track, and a camerawork's value is a number from
/// a list no sample names (a-timesheet-exports-as-tdts-Q1). A number's ring
/// is not written either — no sample rings one, and a plain number is the
/// key drawing all the same (🗣️I-185-Q3: 「취급자체는 원화인데 동그라미 없는
/// 번호 … 문제없음」).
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

String buildTdtsContent({
  required Cut cut,

  /// The cut NUMBER as the sheet writes it — the cut's NAME, as the XDTS's.
  required String cutLabel,

  /// The project's episode, as its printed sheet's header writes it.
  String episode = '',

  /// The mark a drawing with no cel number wears (as the XDTS's).
  required InbetweenMark unnamedMark,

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
  Map<String, dynamic> fieldOf(int fieldId, List<Layer> layers) => {
    'fieldId': fieldId,
    'tracks': [
      for (var track = 0; track < layers.length; track += 1)
        {
          'frames': [
            for (final (:frame, :value, ring: _) in digitalSheetCelColumn(
              layers[track],
              duration: duration,
              playbackFrameCount: sources.playbackFrameCount,
              unnamedMark: unnamedMark,
            ))
              {
                'data': [
                  {
                    'fontColorId': 0,
                    'id': 0,
                    'values': [value],
                  },
                ],
                'frame': frame,
              },
          ],
          'trackNo': track,
        },
    ],
  };
  List<String> namesOf(List<Layer> layers) => [
    for (final layer in layers) layer.name,
  ];

  final json = <String, dynamic>{
    'timeSheets': [
      {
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
            'color': 0,
            'direction': '',
            'duration': duration,
            'fields': [
              if (sources.actionLayers.isNotEmpty)
                fieldOf(tdtsFieldAction, sources.actionLayers),
              if (sources.cellLayers.isNotEmpty)
                fieldOf(tdtsFieldCell, sources.cellLayers),
            ],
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
              {
                'fieldId': tdtsFieldDialog,
                'names': [for (final slot in sources.seLayers) slot.layer.name],
              },
              {
                'fieldId': tdtsFieldCell,
                'names': namesOf(sources.cellLayers),
              },
              {
                'fieldId': tdtsFieldCamerawork,
                'names': namesOf(sources.instructionLayers),
              },
            ],
          },
        ],
      },
    ],
    'version': tdtsVersion,
  };
  return '$tdtsFileIdentifier\n'
      '${const JsonEncoder.withIndent('    ').convert(json)}\n';
}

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
