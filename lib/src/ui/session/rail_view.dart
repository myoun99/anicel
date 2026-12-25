import 'package:flutter/foundation.dart';

import '../../models/attached_layer_resolve.dart' show attachRowsFoldedAway;
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_link_registry.dart';
import '../../models/project.dart';
import '../../models/track.dart';
import '../../models/track_id.dart';
import '../../models/track_transform_lane_carrier.dart';
import '../../services/project_lookup.dart' show projectRowStacks;
import '../timeline/lane_graph.dart' show LaneGraphsView;
import '../timeline/property_lane_model.dart'
    show laneGroupKey, parseLaneGroupKey;
import '../timeline/timeline_row_filter.dart';
import '../timeline/timeline_section_policy.dart';

/// The standing law's shape (`Standing.keepStandingShown`), for the doors
/// that seat a row outside the session's own rebuild.
typedef StandingLaw = void Function({bool reveal, bool filterSparesStanding});

/// What the rows of one stack fold and twirl ([RailView.readFolds]).
typedef _StackFolds = ({
  Set<LayerId> foldedAway,
  Set<LayerId> twirled,
  Set<String> groups,
});

/// THE RAIL'S VIEW — which layer rows the rail leaves off the screen: by a
/// choice of the user's that is not the document's, the hidden sections and
/// the row filter; by the rows' own folds, the folded attach groups — and
/// which it opens up: the property-lane twirls and their groups (the rows'
/// own too), and the graphs standing in a group's lanes' place. It outlives
/// the panels that draw it (a tab switch keeps it).
///
/// 🚨★★★F-360 (유저 2026-10-14: 「어태치레이어 분명 접은채로 저장했는데
/// 다시열면 펼쳐져있음. fx나 폴더나 이런 접음/펼침상태가 기록이 안되는건지?
/// 제대로 기록되도록」): THE FOLDS AND TWIRLS ARE THE ROWS' — `Layer.collapsed`,
/// `Layer.lanesExpanded`, `Layer.expandedLaneGroups`, the folder's path:
/// written by one command on every row of the row's head, undone, saved.
/// What is here of them is the rail's READING of the document
/// ([readFolds]), which nothing outside can write. ↩️They were view state
/// here — session-only, never saved, kept in agreement across a link group
/// and a head by [followLinks] and [followHeads] beside a folder's fold
/// that the commands carried — two ways for one fold.
///
/// 🚨F-169 (유저 2026-09-24): 「보이는거만 선택가능하고 안보이는거 선택되는
/// 상황엔 다른 보이는레이어 선택하도록」. The three lived on the workspace, and
/// the session's hand-off — a delete, an undo — could not ask whether the row
/// it picked was on screen. It picked one inside a folded attach group, and
/// the rail unfolded that row to show where you stood. They live here so the
/// law that keeps you on a shown row ([Standing.keepStandingShown]) reads
/// the same three the grids draw by.
///
/// 🚨The twirls joined them with I-7 (a project per tab): they name LAYER
/// IDS, which are the project's — every new project's first layer has the
/// same one — so a set the workspace kept for the window twirled the layer
/// open in every tab, and undoing a twirl in one project reached a set the
/// others were reading.
class RailView {
  /// SE/camera sections hidden from the grids (the timeline toolbar's
  /// toggles, the retired section fold's replacement).
  final ValueNotifier<Set<TimelineSection>> hiddenSections = ValueNotifier(
    const <TimelineSection>{},
  );

  /// The SE and camera sections PINNED: kept at the top of the rows while
  /// the rest scroll under them (🗣️F-689, 유저 2026-12-10: 「각 버튼 위에
  /// 섹션 고정 버튼 넣음 … 동작은 엑셀이나 구글스프레드시트 행/열 고정이랑
  /// 똑같음」). A pin outlives its section's hiding: shown again, the
  /// section comes back pinned (F-689-Q1 「고정은 기억된다」 — 「다시
  /// 표시켜면 고정된상태로 켜짐」).
  final ValueNotifier<Set<TimelineSection>> pinnedSections = ValueNotifier(
    const <TimelineSection>{},
  );

  /// Whether the conte panel shows its WORDS row at the foot of each
  /// track's rows (🗣️I-219, 유저 2026-12-12: 「섹션옵션에서 표시/비표시
  /// 가능」) — the sections flyout's switch, kept where the sections' shows
  /// are ([ProjectResume.conteWordsHidden]).
  final ValueNotifier<bool> conteWordsShown = ValueNotifier(true);

  /// The row FILTER (R2): hides layer rows failing its facets. One filter
  /// across the surfaces (R5 #9) — the timeline, the sheet and the
  /// storyboard read this same value.
  final ValueNotifier<TimelineRowFilter> rowFilter = ValueNotifier(
    TimelineRowFilter.none,
  );

  /// Rows an ATTACH fold takes off the screen (UI-R20 #9): the rows a base's
  /// attach group stacks on a side the base folded (`Layer.foldedAttaches`,
  /// I-175 — [readFolds]). Default open: a fresh attach layer must be
  /// visible the moment it is made.
  ValueListenable<Set<LayerId>> get attachFoldedRowIds =>
      _attachFoldedRowIds;
  final _attachFoldedRowIds = ValueNotifier(const <LayerId>{});

  /// Layers whose AE-style property-lane twirl-down is open
  /// (`Layer.lanesExpanded`). The walk reads it too: property rows are
  /// stops (R10 #19).
  ///
  /// ⛔Layers ONLY: its readers take an id here for a layer's — the
  /// timeline's legend shuts every row it holds, and counts them to say
  /// whether anything is open. The V row is no layer; its twirl is its
  /// track's ([twirledTrackIds]).
  ValueListenable<Set<LayerId>> get expandedLaneLayerIds =>
      _expandedLaneLayerIds;
  final _expandedLaneLayerIds = ValueNotifier(const <LayerId>{});

  /// LANE GROUPS twirled open inside a row's twirl-down (AE group collapse
  /// — default collapsed; `Layer.expandedLaneGroups`, and the V row's
  /// `Track.expandedLaneGroups` on its lane carrier). Keyed by
  /// `laneGroupKey`, because a row carries more than one group: Transform,
  /// plus one header per R6 effect.
  ValueListenable<Set<String>> get expandedLaneGroupKeys =>
      _expandedLaneGroupKeys;
  final _expandedLaneGroupKeys = ValueNotifier(const <String>{});

  /// Tracks whose V row has its lanes — its fx chain — twirled down
  /// (`Track.lanesExpanded`, F-360). The storyboard reads the track itself;
  /// this tells it when to read again, as the sets above tell the rails.
  ValueListenable<Set<TrackId>> get twirledTrackIds => _twirledTrackIds;
  final _twirledTrackIds = ValueNotifier(const <TrackId>{});

  /// The document the sets above were last read off.
  Project? _foldsReadOff;

  /// The rows' folds and twirls as [project] holds them — the sets above,
  /// each told only where it changed. Asked after every history change,
  /// after a write outside history that opens a fold (the standing law's
  /// reveal), and when the session is made: a fold is not written anywhere
  /// else. Free while the project is the one it last read.
  void readFolds(Project? project) {
    if (identical(project, _foldsReadOff)) {
      return;
    }
    _foldsReadOff = project;
    final foldedAway = <LayerId>{};
    final twirled = <LayerId>{};
    final groups = <String>{};
    if (project != null) {
      for (final (track: _, cut: _, :rows) in projectRowStacks(project)) {
        final folds = _foldsOf[rows] ??= _foldsAmong(rows);
        foldedAway.addAll(folds.foldedAway);
        twirled.addAll(folds.twirled);
        groups.addAll(folds.groups);
      }
    }
    final tracks = <TrackId>{};
    for (final track in project?.tracks ?? const <Track>[]) {
      if (track.lanesExpanded) {
        tracks.add(track.id);
      }
      for (final laneId in track.expandedLaneGroups) {
        groups.add(laneGroupKey(trackTransformLaneCarrierId(track.id), laneId));
      }
    }
    _tell(_attachFoldedRowIds, foldedAway);
    _tell(_expandedLaneLayerIds, twirled);
    _tell(_expandedLaneGroupKeys, groups);
    _tell(_twirledTrackIds, tracks);
  }

  /// The folds and twirls of one stack's rows, and each stack's read off it
  /// once: a write hands on the rows it did not change.
  ///
  /// ↩️Every history change read every row of every cut again (검증/서피스,
  /// 2026-12-24: 20–29 of a cut hand's ~230 ms at 1500 cuts, card
  /// a-cut-hand-still-walks-every-cut-of-a-long-film).
  static final Expando<_StackFolds> _foldsOf = Expando("a stack's folds");

  static _StackFolds _foldsAmong(List<Layer> rows) => (
    foldedAway: attachRowsFoldedAway(rows),
    twirled: {
      for (final row in rows)
        if (row.lanesExpanded) row.id,
    },
    groups: {
      for (final row in rows)
        for (final laneId in row.expandedLaneGroups)
          laneGroupKey(row.id, laneId),
    },
  );

  static void _tell<T>(ValueNotifier<Set<T>> rows, Set<T> next) {
    if (!setEquals(next, rows.value)) {
      rows.value = next;
    }
  }

  /// The HEADER GRAPHS (I-89 ③): which lane groups stand open as a graph,
  /// and the lanes pinned to every graph. View state, followed across a
  /// link group and a head ([followLinks], [followHeads]): a graph and a
  /// pin are keyed by a row's lane, as an open group is.
  ///
  /// 🗣️A VIEW SETTING (유저 답 F-360-Q1 「보기 설정처럼 — 저장은 되고 언두는
  /// 안 됨」): the file keeps it beside the project with the zooms and the
  /// scrolls (`ProjectResume.laneGraphs`), and turning one takes no undo
  /// step and marks nothing unsaved — where the groups it stands in are the
  /// rows' folds (F-360), undone and saved with the project.
  final ValueNotifier<LaneGraphsView> laneGraphs = ValueNotifier(
    LaneGraphsView.none,
  );

  /// The layer rows standing BIG (I-187) — three rows tall, their controls
  /// on the first.
  ///
  /// 🗣️A VIEW SETTING, as the graphs are (유저 I-187 2026-12-01: 「언두로는
  /// 기록안되게(tvp도 그럼). 대신 상태로는 저장되게」): the file keeps it beside
  /// the project (`ProjectResume.bigRows`), a press takes no undo step, and
  /// every use of a linked row and every row of a head stands with it
  /// (F-302 — [followLinks], [followHeads]).
  final ValueNotifier<Set<LayerId>> bigRowIds = ValueNotifier(
    const <LayerId>{},
  );

  // ↩️The STORYBOARD rail kept three twirl sets of its own here — its S
  // rows' lanes (by `seRowKey`), its V rows' lanes (by track id) and the
  // groups under them — session-only, and the S rows' apart from the very
  // rows the timeline twirls. They are the rows' and the tracks' since
  // F-360's second half: the S rows' come in the sets above with every
  // layer's, and a V row's are its track's ([twirledTrackIds]).

  /// The link table the graphs were last made to agree with.
  LayerLinkRegistry? _followed;

  /// 🗣️F-302 (유저 2026-10-05): 「겸용컷, 레이어에서 fx 접기펼치기,
  /// 폴더/어태치 접기/펼치기 버튼도 공유. 지금 겸용컷별로 독립적임. 펼친
  /// 상태 접힌 상태 공유하라는것. 법통일」 — a row that JOINED a link group
  /// wears the group's graphs and pins: its CANONICAL row's
  /// ([LayerLinkGroup.canonical] — the row a 겸용 cut was made from).
  ///
  /// A press reaches every use of its row by itself (the presses take the
  /// row's other uses along), so the graphs already agree inside every
  /// group that stood; this is for the uses a command just made — a new 겸용
  /// cut's rows have ids no graph was ever opened by. Asked after a
  /// command, an undo and a redo, and it answers at once while [links] is
  /// the table it last saw.
  ///
  /// ↩️It made the rows' folds and twirls agree too, until F-360 put them on
  /// the rows: a new use is born wearing them, as it is born wearing its
  /// name.
  void followLinks(LayerLinkRegistry links) {
    if (identical(links, _followed)) {
      return;
    }
    _followed = links;
    Map<K, V> likeCanonical<K, V>(Map<K, V> worn, _RowKeys<K> keys) =>
        _wornLikeCanonical(worn, links, keys);
    _follow(likeCanonical);
  }

  /// Rows that wear ONE head though no link holds them — a track's conte
  /// rows at one seat (I-73, 유저 2026-10-08: 「콘티레이어 권고한대로 머리만
  /// 한벌 ok. 맘에드는생각이야. 겸용컷이랑 같은 느낌이네」) — open their
  /// graphs as one, as a link group's rows do ([followLinks]).
  ///
  /// A press reaches every row of the family by itself, so inside a family
  /// that stood the graphs already agree; this is for the row a command
  /// just made — a new cut's conte, an attach row added to one — which
  /// takes on what the others wear. ⚠️No row of a family is its canonical
  /// one (the head is whichever cut comes first, and a cut can be put
  /// before it), so the rule asks the family: where ANY row has one, every
  /// row has.
  ///
  /// [families] is read once, and only while a graph is open, a lane pinned
  /// or a row big: it is asked after every history change, a stroke's
  /// included.
  ///
  /// ↩️The folds and the twirls were followed here too, until F-360 — the
  /// row a command makes in a family wears them: a conte row its track's
  /// structure's (`ConteHead`, F-343), a camera the track's camera head
  /// (`cameraWearingHeadOf`).
  void followHeads(Iterable<List<LayerId>> families) {
    List<List<LayerId>>? read;
    List<List<LayerId>> every() => read ??= families.toList();
    Map<K, V> acrossFamilies<K, V>(Map<K, V> worn, _RowKeys<K> keys) =>
        worn.isEmpty ? worn : _wornAcrossFamilies(worn, every(), keys);
    _follow(acrossFamilies);
  }

  /// What the rail keeps by a row — its open graphs and its pins, by the
  /// row's LANE, and whether it stands big, by the ROW (I-187) — made to
  /// wear what [wear] says, told only where that changed. ONE rule for the
  /// three: the big rows are the third that follows a row the way the
  /// graphs do, so the rule took their keys as its parameter
  /// ([_RowKeys]).
  ///
  /// ↩️The groups open inside a row's lanes were the third — 「ONE rule for
  /// the three, so a group and the graph standing in its lanes cannot
  /// follow a row two ways」. F-360 put the groups on the rows, so a group
  /// follows its row by the head's one command and a born row's head, and a
  /// graph — a view setting (F-360-Q1) — by this. They agree
  /// on every row that is born from another — a new use and a new conte
  /// row take the rows they come from — and on every press, which reaches
  /// both through the same head.
  void _follow(
    Map<K, V> Function<K, V>(Map<K, V> worn, _RowKeys<K> keys) wear,
  ) {
    final graphs = laneGraphs.value;
    final followed = graphs.copyWith(
      open: wear(graphs.open, _byLane),
      pinned: wear(_worn(graphs.pinned), _byLane).keys.toSet(),
    );
    if (followed != graphs) {
      laneGraphs.value = followed;
    }
    _tell(bigRowIds, wear(_worn(bigRowIds.value), _byRow).keys.toSet());
  }

  /// Every set above, as ONE listenable: what a surface that draws a rail
  /// rebuilds on — the timeline's tab, the conte's, the folded row.
  ///
  /// 🚨F-408 (유저 2026-10-19: 「콘티패널은 한번 솔로 적용하면 다시
  /// 클릭해서 되돌리기가 안됨. 사본인거같으니 법 통일」): each surface
  /// listed the sets by hand, and the conte's list had no [rowFilter] — a
  /// solo set there was never drawn, and its legend, still holding the
  /// filter it was built with, set the same solo again at the next press.
  late final Listenable drawn = Listenable.merge([
    hiddenSections,
    pinnedSections,
    conteWordsShown,
    rowFilter,
    _attachFoldedRowIds,
    _expandedLaneLayerIds,
    _expandedLaneGroupKeys,
    _twirledTrackIds,
    laneGraphs,
    bigRowIds,
  ]);

  void dispose() {
    hiddenSections.dispose();
    pinnedSections.dispose();
    conteWordsShown.dispose();
    rowFilter.dispose();
    _attachFoldedRowIds.dispose();
    _expandedLaneLayerIds.dispose();
    _expandedLaneGroupKeys.dispose();
    _twirledTrackIds.dispose();
    laneGraphs.dispose();
    bigRowIds.dispose();
  }
}

/// How a set the rail keeps by a row names its rows ([RailView._follow]):
/// the row a key is of, and the same key on another row.
typedef _RowKeys<K> = ({
  LayerId? Function(K key) rowOf,
  K Function(K key, LayerId row) on,
});

/// Kept by a row's LANE (`laneGroupKey`): the graphs and the pins.
final _RowKeys<String> _byLane = (
  rowOf: (key) => parseLaneGroupKey(key)?.layerId,
  on: (key, row) => laneGroupKey(row, parseLaneGroupKey(key)!.laneId),
);

/// Kept by the ROW itself: the big rows.
final _RowKeys<LayerId> _byRow = (rowOf: (row) => row, on: (_, row) => row);

/// A set of keys as what its rows wear: each key, worn.
Map<K, bool> _worn<K>(Set<K> keys) => {for (final key in keys) key: true};

/// [worn] — what rows wear, by [keys] — with every use of a link group's
/// row wearing what its CANONICAL row wears, key by key, and nothing of its
/// own ([RailView.followLinks]).
Map<K, V> _wornLikeCanonical<K, V>(
  Map<K, V> worn,
  LayerLinkRegistry links,
  _RowKeys<K> keys,
) {
  final next = Map<K, V>.of(worn);
  for (final group in links.groups) {
    final uses = {for (final member in group.members) member.layerId};
    final canonical = [
      for (final entry in worn.entries)
        if (keys.rowOf(entry.key) == group.canonical.layerId) entry,
    ];
    next.removeWhere((key, _) => uses.contains(keys.rowOf(key)));
    for (final use in uses) {
      for (final MapEntry(:key, :value) in canonical) {
        next[keys.on(key, use)] = value;
      }
    }
  }
  return next;
}

/// [worn] with every row of a family wearing, lane by lane, what any row of
/// it wears — a row keeps its own where it has one ([RailView.followHeads]):
/// a conte's Transform and effect groups, twirled on the storyboard's conte
/// row as on the timeline's (I-73 ④ⓔ), and the graphs in their place. A row
/// a command just made takes on what the others show, so the rows a
/// projection row draws do not come and go with the cut it stands in.
///
/// What the family wears is gathered by each key as it stands on the
/// family's first row, so one lane — or the row itself — is one entry
/// whichever row wore it.
Map<K, V> _wornAcrossFamilies<K, V>(
  Map<K, V> worn,
  List<List<LayerId>> families,
  _RowKeys<K> keys,
) {
  final next = Map<K, V>.of(worn);
  for (final family in families) {
    final members = family.toSet();
    final across = <K, V>{};
    for (final MapEntry(:key, :value) in worn.entries) {
      if (keys.rowOf(key) case final row? when members.contains(row)) {
        across.putIfAbsent(keys.on(key, family.first), () => value);
      }
    }
    for (final member in family) {
      for (final MapEntry(:key, :value) in across.entries) {
        next.putIfAbsent(keys.on(key, member), () => value);
      }
    }
  }
  return next;
}
