import 'dart:convert';
import 'dart:typed_data';

import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/font_face_facts.dart';
import 'package:anicel/src/models/fx_plugin_description.dart';
import 'package:anicel/src/models/sheet_paper.dart';
import 'package:anicel/src/models/sheet_template.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/user_sheet_form.dart';
import 'package:anicel/src/services/brush_tip_library_service.dart';
import 'package:anicel/src/services/font_file_reader.dart';
import 'package:anicel/src/services/font_library_service.dart';
import 'package:anicel/src/services/fx_plugins/fx_plugin_library_service.dart';
import 'package:anicel/src/services/sheet_form_library_service.dart';

import 'font_file_fixture.dart';
import 'fx_plugin_file.dart';
import 'public_settings_kind.dart';

/// The brush tips — a picture each, and the name a brush of the library
/// knows it by.
final publicBrushTips = PublicSettingsKind.folder(
  name: 'brush_tips',
  version: BrushTipLibraryService.indexVersion,
  write: (path) async {
    final service = BrushTipLibraryService(directoryPath: path);
    await service.saveIndex([
      for (final MapEntry(key: name, value: mask) in _sampleTips.entries)
        await service.writeImage(mask, name: name),
    ]);
    return {
      'tips': [
        for (final MapEntry(key: name, value: mask) in _sampleTips.entries)
          _tipFactsOf(name, id: mask.id, size: mask.size, picture: mask),
      ],
    };
  },
  read: (path) async {
    final service = BrushTipLibraryService(directoryPath: path);
    return {
      'tips': [
        for (final tip in await service.loadIndex())
          _tipFactsOf(
            tip.name,
            id: tip.id,
            size: tip.size,
            picture: await service.loadMask(tip.id),
          ),
      ],
    };
  },
);

/// The fonts a person brought — each file, under the name a project that
/// carries it knows it by, and the face it holds.
final publicFonts = PublicSettingsKind.folder(
  name: 'fonts',
  version: FontLibraryService.indexVersion,
  write: (path) async {
    final service = FontLibraryService(directoryPath: path);
    final fonts = [
      for (final MapEntry(key: file, value: bytes) in _sampleFonts.entries)
        (file: file, facts: readFontFaceFacts(bytes)!),
    ];
    for (final MapEntry(key: file, value: bytes) in _sampleFonts.entries) {
      await service.writeFont(file, bytes);
    }
    await service.saveIndex(fonts);
    return {
      'fonts': [
        for (final font in fonts)
          _fontFactsOf(font.file, font.facts, _sampleFonts[font.file]),
      ],
    };
  },
  read: (path) async {
    final service = FontLibraryService(directoryPath: path);
    return {
      'fonts': [
        for (final font in await service.loadIndex())
          _fontFactsOf(font.file, font.facts, await service.readFont(font.file)),
      ],
    };
  },
);

/// The company papers (I-197) — the numbers a person fitted by dragging,
/// and the picture they were fitted on.
final publicSheetForms = PublicSettingsKind.folder(
  name: 'sheet_forms',
  version: SheetFormLibraryService.indexVersion,
  write: (path) async {
    final service = SheetFormLibraryService(directoryPath: path);
    await service.writePicture(_samplePaper.picture, _samplePaperPicture);
    await service.saveIndex(const [_samplePaper]);
    return {
      'papers': [_paperFactsOf(_samplePaper, _samplePaperPicture)],
    };
  },
  read: (path) async {
    final service = SheetFormLibraryService(directoryPath: path);
    return {
      'papers': [
        for (final form in await service.loadIndex())
          _paperFactsOf(form, await service.readPicture(form.picture)),
      ],
    };
  },
);

/// The fx plugins installed (I-132) — what each says of itself, and its
/// WGSL.
final publicFxPlugins = PublicSettingsKind.folder(
  name: 'fx_plugins',
  version: FxPluginLibraryService.indexVersion,
  write: (path) async {
    final service = FxPluginLibraryService(directoryPath: path);
    await service.saveIndex([
      await service.keep((
        source: _samplePluginSource,
        description: _samplePlugin,
      )),
    ]);
    return {
      'plugins': [
        _pluginFactsOf(_samplePlugin, utf8.encode(_samplePluginSource)),
      ],
    };
  },
  read: (path) async {
    final service = FxPluginLibraryService(directoryPath: path);
    return {
      'plugins': [
        for (final plugin in await service.loadIndex())
          _pluginFactsOf(plugin.description, await service.read(plugin.source)),
      ],
    };
  },
);

/// A file's bytes as the facts say them — none where it is gone.
String? _bytesOf(Uint8List? bytes) =>
    bytes == null ? null : base64Encode(bytes);

Map<String, Object?> _tipFactsOf(
  String name, {
  required String id,
  required int size,
  required BrushTipMask? picture,
}) => {
  'name': name,
  'id': id,
  'size': size,
  'covers': picture?.alpha.toList(),
};

/// Two tips someone brought: a diamond, and a slanted hair.
final Map<String, BrushTipMask> _sampleTips = {
  '마름모': _tip('tip-1798000000000-1', [
    [0, 90, 90, 0],
    [90, 255, 255, 90],
    [90, 255, 255, 90],
    [0, 90, 90, 0],
  ]),
  'Hair': _tip('tip-1798000000000-2', [
    [200, 0, 0],
    [0, 255, 0],
    [0, 0, 200],
  ]),
};

BrushTipMask _tip(String id, List<List<int>> rows) => BrushTipMask(
  id: id,
  size: rows.length,
  alpha: Uint8List.fromList([for (final row in rows) ...row]),
);

Map<String, Object?> _fontFactsOf(
  String file,
  FontFaceFacts face,
  Uint8List? bytes,
) => {
  'file': file,
  'family': face.family,
  'weight': face.weight,
  'italic': face.italic,
  'rides in a project': face.ridesInEditedDocuments,
  'bytes': _bytesOf(bytes),
};

/// Two faces someone brought, one its maker keeps out of a project — made
/// here, under names of the library's shape.
final Map<String, Uint8List> _sampleFonts = {
  'public-1-Studio_Hand.ttf': fontFileSaying(
    family: 'Studio Hand',
    weight: 700,
    italic: true,
  ),
  'public-2-Kept_Here.ttf': fontFileSaying(family: 'Kept Here', fsType: 2),
};

/// Where each part of the paper stands, in its own millimetres, and what
/// its header's boxes take.
Map<String, Object?> _paperFactsOf(UserSheetForm form, Uint8List? picture) => {
  'id': form.id,
  'name': form.name,
  'picture': _bytesOf(picture),
  'paper': form.paperFormat.name,
  'bodies': [
    form.bodyAmount,
    form.marginLeftMm,
    form.bodyTopMm,
    form.bodyWidthMm,
    form.bodyHeightMm,
    form.bodyHMarginMm,
  ],
  'actions': [form.keyColAmount, form.keyColWidthMm, form.lastKeyColWidthMm],
  'dialogue': form.dialogColWidthMm,
  'cells': [form.cellsColAmount, form.cellsColWidthMm],
  'cameras': [form.cameraColAmount, form.cameraColWidthMm],
  'rows': [form.headerHeightMm, form.rowHeightMm, form.secondHeightMm],
  'header': [
    form.infoOriginLeftMm,
    form.infoOriginTopMm,
    form.infoTitleHeightMm,
    form.infoBodyHeightMm,
    for (final box in form.info) [box.label, box.widthMm, box.field?.name],
  ],
  'memo': _placeFactsOf(form.memo),
  'logo': _placeFactsOf(form.logo),
};

List<double> _placeFactsOf(SheetDataField place) => [
  place.leftMm,
  place.topMm,
  place.widthMm,
  place.heightMm,
];

/// A paper someone fitted: every number of it its own, so that one read
/// into another's place shows.
const UserSheetForm _samplePaper = UserSheetForm(
  id: 'public-paper',
  name: 'OO 스튜디오',
  picture: 'public-paper.png',
  paperFormat: SheetPaperFormat.jisB4,
  bodyAmount: 2,
  marginLeftMm: 9,
  bodyTopMm: 41,
  bodyHeightMm: 306,
  bodyHMarginMm: 7,
  headerHeightMm: 6.5,
  keyColAmount: 4,
  keyColWidthMm: 5,
  lastKeyColWidthMm: 5.5,
  dialogColWidthMm: 10,
  cellsColAmount: 3,
  cellsColWidthMm: 8,
  cameraColAmount: 1,
  cameraColWidthMm: 11,
  rowHeightMm: 4.25,
  secondHeightMm: 102,
  infoOriginLeftMm: 12,
  infoOriginTopMm: 13,
  infoTitleHeightMm: 3,
  infoBodyHeightMm: 8.5,
  info: [
    (label: '話数', widthMm: 21, field: TimesheetHeaderField.episode),
    (label: 'カット', widthMm: 22, field: TimesheetHeaderField.cut),
    (label: '原画', widthMm: 23, field: null),
  ],
  memo: (leftMm: 14, topMm: 26, widthMm: 150, heightMm: 12),
  logo: (leftMm: 180, topMm: 15, widthMm: 40, heightMm: 16),
);

/// What stands for the paper's picture: the library keeps the bytes it is
/// handed and reads nothing of them.
final Uint8List _samplePaperPicture = Uint8List.fromList(
  utf8.encode('the picture of a paper'),
);

Map<String, Object?> _pluginFactsOf(
  FxPluginDescription plugin,
  Uint8List? source,
) => {
  'id': plugin.id,
  'name': plugin.name,
  'vendor': plugin.vendor,
  'version': plugin.version,
  'can': plugin.can,
  'lanes': [
    for (final lane in plugin.parameters)
      {
        'id': lane.id,
        'label': lane.label,
        'unit': lane.unit.name,
        'default': lane.defaultValue,
        if (lane.isANumber) 'range': [lane.minimum, lane.maximum],
        'words': [for (final choice in lane.choices) choice.label],
      },
  ],
  'source': source == null ? null : utf8.decode(source),
};

/// A plugin someone installed: a lane of every kind spec 2 has.
final FxPluginDescription _samplePlugin = fxPluginDescriptionOf(
  'public.sample',
  name: 'Sample Glow',
  vendor: 'OO Studio',
  version: '1.2',
  params: const [
    {
      'id': 'amount',
      'kind': 'number',
      'label': 'Amount',
      'default': 12.5,
      'min': -10,
      'max': 200,
    },
    {
      'id': 'turn',
      'kind': 'angle',
      'label': 'Turn',
      'default': 45,
      'min': -360,
      'max': 360,
    },
    {
      'id': 'tint',
      'kind': 'color',
      'label': 'Tint',
      'default': [1, 0.5, 0, 1],
    },
    {'id': 'centre', 'kind': 'point', 'label': 'Centre'},
    {'id': 'inside', 'kind': 'checkbox', 'label': 'Inside', 'default': true},
    {
      'id': 'shape',
      'kind': 'menu',
      'label': 'Shape',
      'choices': [
        {'id': 'round', 'label': 'Round'},
        {'id': 'star', 'label': 'Star'},
      ],
      'default': 1,
    },
    {'id': 'map', 'kind': 'layer', 'label': 'Map'},
  ],
);

/// What stands for its WGSL: the library keeps the text it is handed and
/// opens nothing. ⚠️One line, no end to it: git writes a text file's line
/// ends as the machine's own, and the sample would not be the one saved.
const String _samplePluginSource = '// the kernel of a sample';
