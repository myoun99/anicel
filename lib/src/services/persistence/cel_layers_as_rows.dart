import '../../models/brush_frame_key.dart';
import '../../models/cel_owners.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_link_registry.dart';
import '../../models/project.dart';
import '../../models/track.dart';
import '../../models/track_conte.dart';
import '../../models/track_id.dart';
import 'anicel_project_carry.dart' show savedCutJson;
import 'cel_names_in_file.dart';
import 'rows_of_cel_layers.dart';

/// The layers inside a project's cels as an Anicel from before cels held any
/// reads them: attach rows under the row whose cels hold them (format 47,
/// card a-cel-holds-layers-of-its-own).
///
/// 🗣️유저 2026-12-29: 「클튜임포트 기준대로 어태치로 분해」 — an older Anicel
/// opens a newer file and shows what it can (유저 2026-12-09), and a cel's
/// layers it knows nothing of would be pictures gone from its screen.
///
/// 🚨MADE AS A FILE IS WRITTEN, AND READ BY NO ANICEL THAT KNOWS BETTER. The
/// layers are written once, in their cel (`Frame.toJson`); a row here is
/// marked with the row it is made of ([_madeOf]), and a reader that knows
/// the mark takes it out before anything reads the project ([takenOutOf]).
/// So what these rows cannot hold — a folder, a box's own strength — is lost
/// to no one who can show it.
///
/// ⚠️Their cels are the pictures' names in the file ([names]): the reader
/// that takes the rows out reads the names off them, and works out nothing
/// of how the writer lined the layers up.
final class CelLayersAsRows {
  const CelLayersAsRows._(this._rows, this._groups);

  final List<_Row> _rows;

  /// The rows that are one across cuts, as the row they are made of is.
  final List<LayerLinkGroup> _groups;

  /// The ones [project]'s file is written with beside its own.
  factory CelLayersAsRows.of(Project project) {
    final rows = <_Row>[];
    final madeOf = <(CutId, LayerId), List<RowOfCelLayers>>{};
    for (final track in project.tracksOfEveryTimeline) {
      for (final cut in track.cuts) {
        for (final made in rowsOfCelLayersIn(cut)) {
          rows.add((
            at: LayerLinkMember(
              trackId: track.id,
              cutId: cut.id,
              layerId: made.row.id,
            ),
            of: made.of,
            cels: [for (final cel in made.row.frames) cel.id],
          ));
          (madeOf[(cut.id, made.of)] ??= []).add(made);
        }
      }
    }
    return CelLayersAsRows._(rows, [
      if (madeOf.isNotEmpty)
        for (final group in project.linkRegistry.groups)
          ..._linkedAs(group, madeOf),
    ]);
  }

  /// The link groups of the rows [madeOf] the members of [group]: one for
  /// each line of theirs, its members in [group]'s order — so the first of
  /// them is where an older Anicel looks for the pictures.
  static Iterable<LayerLinkGroup> _linkedAs(
    LayerLinkGroup group,
    Map<(CutId, LayerId), List<RowOfCelLayers>> madeOf,
  ) {
    final lines = <CelLayerLine, List<LayerLinkMember>>{};
    for (final member in group.members) {
      for (final made in [...?madeOf[(member.cutId, member.layerId)]]) {
        (lines[made.line] ??= []).add(
          LayerLinkMember(
            trackId: member.trackId,
            cutId: member.cutId,
            layerId: made.row.id,
          ),
        );
      }
    }
    return [
      for (final MapEntry(key: line, value: members) in lines.entries)
        if (members.length > 1)
          LayerLinkGroup(
            id: '${group.id}${spelledLine(line)}',
            members: members,
          ),
    ];
  }

  /// [project] with what its file says of the rows outside its cuts: their
  /// links, and their places in the structure of a track's conte. [project]
  /// itself where it makes none.
  Project toldIn(Project project) => _rows.isEmpty
      ? project
      : project.copyWith(
          linkRegistry: project.linkRegistry.copyWith(
            groups: [...project.linkRegistry.groups, ..._groups],
          ),
          timelines: [
            for (final timeline in project.timelines)
              timeline.copyWith(
                tracks: [
                  for (final track in timeline.tracks)
                    track.copyWith(conte: _conteWithItsRows(track)),
                ],
              ),
          ],
        );

  /// The rows [project] — a project's JSON as it was written — holds, taken
  /// out of it with all that is said of them.
  factory CelLayersAsRows.takenOutOf(Map<String, dynamic> project) {
    final rows = <_Row>[];
    for (final timeline in _mapsIn(project['timelines'])) {
      for (final track in _mapsIn(timeline['tracks'])) {
        for (final cut in _mapsIn(track['cuts'])) {
          rows.addAll(_rowsTakenOutOf(cut, track));
        }
      }
    }
    if (rows.isEmpty) {
      return const CelLayersAsRows._([], []);
    }
    final taken = {for (final row in rows) (row.at.cutId, row.at.layerId)};
    final groups = <LayerLinkGroup>[];
    _taken(
      (project['linkRegistry'] as Map<String, dynamic>?)?['groups'],
      (json) {
        final group = LayerLinkGroup.fromJson(json);
        final canonical = group.canonical;
        if (!taken.contains((canonical.cutId, canonical.layerId))) {
          return false;
        }
        groups.add(group);
        return true;
      },
    );
    return CelLayersAsRows._(rows, groups);
  }

  static List<_Row> _rowsTakenOutOf(
    Map<String, dynamic> cut,
    Map<String, dynamic> track,
  ) {
    final rows = <_Row>[];
    final riding = <Object?>{};
    _taken(cut['layers'], (json) {
      final of = json[_madeOf];
      if (of == null) {
        return false;
      }
      riding.add(json['conteKey']);
      rows.add((
        at: LayerLinkMember(
          trackId: TrackId.fromJson(track['id'] as Map<String, dynamic>),
          cutId: CutId.fromJson(cut['id'] as Map<String, dynamic>),
          layerId: LayerId.fromJson(json['id'] as Map<String, dynamic>),
        ),
        of: LayerId.fromJson(of as Map<String, dynamic>),
        cels: [
          for (final cel in _mapsIn(json['frames']))
            FrameId.fromJson(cel['id'] as Map<String, dynamic>),
        ],
      ));
      return true;
    });
    if (track['conte'] case final Map<String, dynamic> conte) {
      for (final side in const ['below', 'above']) {
        _taken(conte[side], (entry) => riding.contains(entry['key']));
      }
    }
    return rows;
  }

  /// What the file calls the pictures of [project], these rows in it.
  ///
  /// [was]: what the file it is saved into called them. A picture no cel of
  /// [project] shows any more keeps its name there while that is free: such
  /// a one is left where its bytes lie for an undo
  /// (`AnicelFileService.save`), and a new name would write it again.
  CelNamesInFile names(Project project, {CelNamesInFile? was}) {
    final naming = _Naming(project);
    final linked = LayerLinkRegistry(groups: _groups);
    for (final (:at, :of, :cels) in _rows) {
      naming.inARow(
        cels,
        madeOf: (trackId: at.trackId, cutId: at.cutId, layerId: of),
        filed: linked.canonicalOf(
          trackId: at.trackId,
          cutId: at.cutId,
          layerId: at.layerId,
        ),
      );
    }
    for (final track in project.tracksOfEveryTimeline) {
      for (final cut in track.cuts) {
        for (final (row, cel) in celsHoldingLayersIn(cut)) {
          naming.inItsOwnPlace(
            cel,
            row: (trackId: track.id, cutId: cut.id, layerId: row.id),
          );
        }
      }
    }
    if (was != null) {
      naming.keepTheUnshownOf(was);
    }
    return naming.done();
  }
}

/// One of the rows: where it is, the row it is made of, and its cels.
typedef _Row = ({LayerLinkMember at, LayerId of, List<FrameId> cels});

typedef _RowAddress = ({TrackId trackId, CutId cutId, LayerId layerId});

/// [CelLayersAsRows.names] on its way.
final class _Naming {
  _Naming(this._project);

  final Project _project;
  final Map<BrushFrameKey, BrushFrameKey> _named = {};

  /// The cels whose own place is settled, each by the key of its first
  /// layer's picture, and whether that place is another layer's: a linked
  /// cel is met in every cut.
  final Map<BrushFrameKey, bool> _placed = {};

  /// 🚨Each first layer's picture whose place another has taken, and that has
  /// no name yet, is named last: its own name is the other's, and two would
  /// be one entry.
  CelNamesInFile done() {
    for (final MapEntry(key: place, value: taken) in _placed.entries) {
      if (taken) {
        _named[place] ??= _keyAt(
          LayerLinkMember(
            trackId: place.trackId,
            cutId: place.cutId,
            layerId: place.layerId,
          ),
          PictureId.first(celOfLayer(place.pictureId)),
        );
      }
    }
    return _named.isEmpty ? CelNamesInFile.none : CelNamesInFile(_named);
  }

  BrushFrameKey _keyAt(LayerLinkMember at, PictureId picture) =>
      BrushFrameKey(
        projectId: _project.id,
        trackId: at.trackId,
        cutId: at.cutId,
        layerId: at.layerId,
        pictureId: picture,
      );

  /// Where the store keeps [row]'s pictures.
  LayerLinkMember _homeOf(_RowAddress row) =>
      _project.linkRegistry.canonicalOf(
        trackId: row.trackId,
        cutId: row.cutId,
        layerId: row.layerId,
      );

  /// The pictures [cels] show, in a row an older Anicel reads at [filed].
  void inARow(
    List<FrameId> cels, {
    required _RowAddress madeOf,
    required LayerLinkMember filed,
  }) {
    final home = _homeOf(madeOf);
    for (final cel in cels) {
      if (layerShownBy(cel) case final picture?) {
        _named[_keyAt(home, picture)] ??= _keyAt(filed, PictureId.first(cel));
      }
    }
  }

  /// The one picture of [cel] no row shows, which stands in the cel's own
  /// place — the highest, where a file leaves out more than one.
  void inItsOwnPlace(Frame cel, {required _RowAddress row}) {
    final home = _homeOf(row);
    final place = _keyAt(home, PictureId.first(cel.id));
    if (_placed.containsKey(place)) {
      return;
    }
    final standing = [
      for (final layer in cel.layers.layers)
        _keyAt(home, PictureId.at(cel.id, layer.number)),
    ].where((picture) => !_named.containsKey(picture)).lastOrNull;
    _placed[place] = standing != place;
    if (standing != null && standing != place) {
      _named[standing] = place;
    }
  }

  /// The names [was] gave the pictures no cel shows any more, each kept
  /// while no picture shown has taken it.
  void keepTheUnshownOf(CelNamesInFile was) {
    final owners = CelOwners(_project);
    final taken = {..._named.values};
    for (final MapEntry(:key, value: name) in was.entries) {
      final free =
          !taken.contains(name) &&
          (_named.containsKey(name) || !owners.stillHold(name));
      if (free && !_named.containsKey(key) && !owners.stillHold(key)) {
        _named[key] = name;
      }
    }
  }
}

/// What marks one of the rows in a cut's JSON: the row it is made of. No
/// Anicel from before reads it, and one it saves as another is without it —
/// a row of its own from then on.
const _madeOf = 'innerOf';

/// [cut]'s JSON as a file holds it: what a file keeps of it ([savedCutJson]),
/// with the rows made of its cels' layers each directly under the row it is
/// made of ([CelLayersAsRows]).
Map<String, dynamic> cutJsonWithRowsOfCelLayers(Cut cut) {
  final json = savedCutJson(cut);
  final made = rowsOfCelLayersIn(cut);
  if (made.isEmpty) {
    return json;
  }
  final layers = json['layers']! as List<dynamic>;
  return {
    ...json,
    'layers': [
      for (final (index, row) in cut.layers.indexed) ...[
        for (final under in made)
          if (under.of == row.id)
            {
              ...under.row.toJson(posedOn: cut.canvasSize),
              _madeOf: row.id.toJson(),
            },
        layers[index],
      ],
    ],
  };
}

/// [track]'s conte structure with the rows made of the layers in its rows'
/// cels, each directly under the row it is made of in every cut that wears
/// it: named by no key of the structure, an older Anicel would take one
/// cut's for another's at the same seat (`trackWithItsConteLaid`).
TrackConte _conteWithItsRows(Track track) {
  final made = <ConteKey?, Map<CelLayerLine, Layer>>{};
  for (final cut in track.cuts) {
    for (final (:of, :line, :row) in rowsOfCelLayersIn(cut)) {
      if (row.conteKey != null) {
        (made[cut.layers.byId(of)!.conteKey] ??= {})[line] ??= row;
      }
    }
  }
  if (made.isEmpty) {
    return track.conte;
  }
  List<ConteEntry> under(ConteKey? key, {ConteKey? parent}) {
    final lines = made[key] ?? const <CelLayerLine, Layer>{};
    return [
      for (final row
          in (lines.keys.toList()..sort(byHeight)).map((line) => lines[line]!))
        ConteEntry(
          key: row.conteKey!,
          head: ConteHead.of(row),
          parent: parent,
          kind: row.kind,
          attachedMode: row.attachedMode,
        ),
    ];
  }

  List<ConteEntry> withTheirs(List<ConteEntry> entries) => [
    for (final entry in entries) ...[
      ...under(entry.key, parent: entry.parent),
      entry,
    ],
  ];
  return TrackConte(
    base: track.conte.base,
    below: [...withTheirs(track.conte.below), ...under(null)],
    above: withTheirs(track.conte.above),
  );
}

Iterable<Map<String, dynamic>> _mapsIn(Object? list) =>
    (list as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();

/// Takes out of [list] each map [asked] says yes to.
void _taken(Object? list, bool Function(Map<String, dynamic> json) asked) =>
    (list as List<dynamic>?)?.removeWhere(
      (json) => asked(json as Map<String, dynamic>),
    );
