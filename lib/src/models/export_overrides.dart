import '../core/collection_equality.dart';
import '../core/frozen_collections.dart';
import '../core/read_each_once.dart';
import 'cut_id.dart';
import 'export_cel_kind.dart';
import 'frame_id.dart';
import 'layer_id.dart';
import 'xdts_sheet_half.dart';

/// One drawing of a cut, named by the row it stands on and the cel it is —
/// what the Cels tab's list switches, and what a direction is laid over.
typedef ExportCelRef = ({LayerId row, FrameId cel});

/// One direction drawing laid over one drawing ([ExportCelRef] each).
typedef ExportDirectionOver = ({ExportCelRef cel, ExportCelRef direction});

/// One file of one of the cut's documents ([ExportCelKind.isDocument]): a
/// page of its timesheet, from 0 — and 0 for a document that is one file —
/// or one of its digital sheet's two files ([half]), which are no page of
/// it: a page turned off is not a digital file turned off, whichever form
/// the sheet is written in next.
typedef ExportDocumentPage = ({
  ExportCelKind document,
  int page,
  XdtsSheetHalf? half,
});

/// The Cels tab's per-cut MANUAL EXCEPTIONS (v10 ⑥ "규칙 적용 후 델타"):
/// what the user hand-flipped away from the preset rules' outcome for one
/// cut. Reset = back on the rules ([backOnTheRules]).
class ExportCelsCutDelta {
  ExportCelsCutDelta({
    Map<LayerId, bool> layerOverrides = const {},
    Set<ExportCelRef> skippedCels = const {},
    Set<ExportDirectionOver> directionOver = const {},
    Set<ExportCelRef> cameraOver = const {},
    Set<ExportCelRef> guidesOver = const {},
    Set<ExportDocumentPage> skippedPages = const {},
    Set<LayerId> offRows = const {},
    Set<ExportCelKind> offDocuments = const {},
    Map<LayerId, bool> filmLayers = const {},
    Map<LayerId, LayerId> axisPicks = const {},
  }) : layerOverrides = frozenMap(layerOverrides),
       skippedCels = frozenSet(skippedCels),
       directionOver = frozenSet(directionOver),
       cameraOver = frozenSet(cameraOver),
       guidesOver = frozenSet(guidesOver),
       skippedPages = frozenSet(skippedPages),
       offRows = frozenSet(offRows),
       offDocuments = frozenSet(offDocuments),
       filmLayers = frozenMap(filmLayers),
       axisPicks = frozenMap(axisPicks);

  /// Per-layer forced include(true)/exclude(false), keyed by id — layer
  /// NAMES are not unique, ids are. A non-empty map is what makes the
  /// label button read 「커스텀」.
  ///
  /// What the files hold: the attach column's checks write it, a line of
  /// the stood row's stack each (export-four-tabs ④, 유저 2026-10-09).
  /// ↩️The list row's switch wrote it while a row of the list was a layer.
  final Map<LayerId, bool> layerOverrides;

  /// The drawings the user turned off in the list, each by the row its
  /// block stands on (F-289, 유저 2026-10-06: 「셀의 프레임버튼 누르면
  /// 내보내기 적용/미적용」). Separate from [layerOverrides] on purpose: a
  /// drawing turned off says "do not write this file" and leaves what the
  /// files hold alone, so the two questions never share a flag.
  ///
  /// The BLOCKS' answers alone: a row's switch has its own ([offRows]).
  /// ↩️It wrote these too, every file of its row (export-four-tabs ③, 유저
  /// 2026-10-09), and what the hand had said of a block was gone once its
  /// row had been off (F-745).
  ///
  /// ↩️It was a set of BUNDLES (`skippedBases`, one tick for every cel of a
  /// row) while the window listed bundles; the list shows drawings now.
  final Set<ExportCelRef> skippedCels;

  /// The direction drawings laid over a drawing when it is written — 유저
  /// 2026-10-06: 「디렉션 레이어는 해당 셀에(레이어의 해당 프레임 그림)
  /// 넣고싶은거라, 예를들어 BG의 1번 그림에 디렉션레이어의 1번을
  /// 얹고싶다거나」. Each direction is the direction row and its drawing in
  /// this cut.
  final Set<ExportDirectionOver> directionOver;

  /// The drawings the camera's work is laid over when they are written —
  /// the band's CAM (F-289, 유저 2026-10-06: 「카메라레이어에 카메라 궤도나
  /// A-B PAN같은 지시를 카메라레이어에 그려지도록 할거거든? 그거를 출력에
  /// 실을용도」; its door made then, the work laid since I-89-Q18). The work
  /// is this cut's camera's, as the canvas writes it.
  final Set<ExportCelRef> cameraOver;

  /// The drawings the cut's guides are laid over when they are written —
  /// the band's 「가이드」 (I-105, 유저 2026-10-16: 「셀 출력시 CAM 적용
  /// 하는거랑 똑같이 거기에 가이드 버튼 만들어서 해당 컷 가이드 그림에
  /// 넣기」), laid as the camera's work is. The guides are this cut's
  /// perspective guides the canvas shows (I-105-Q1).
  final Set<ExportCelRef> guidesOver;

  /// The files of the cut's documents the user turned off in the list — to
  /// a document what [skippedCels] is to a row.
  final Set<ExportDocumentPage> skippedPages;

  /// The rows of the list whose own switch is off, each by the base of the
  /// stack it is: none of their files is written, whatever [skippedCels]
  /// says of each — and that is as it was when the row comes back on.
  ///
  /// 🗣️F-745 (유저 2026-12-22): 「셀출력에서 블록 개별로 on/off한게 행을 출력
  /// on/off하면 사라짐. 행 on/off해도 블록 개별로 한건 남아있도록.」 ↩️The
  /// row's switch had no answer of its own from 10-09 till then: it turned
  /// its files off and on, one by one.
  final Set<LayerId> offRows;

  /// The documents whose row's switch is off: to [skippedPages] what
  /// [offRows] is to [skippedCels].
  final Set<ExportCelKind> offDocuments;

  /// The rows the user put into the cut's film, or took out of it, against
  /// the rules ([exportFilmLayersOf]) — the film's own checks, a line of its
  /// 출력할 레이어 each.
  ///
  /// 🗣️F-618 ① (유저 2026-11-19): 「리스트에서 동영상 누르면 출력할 레이어에
  /// … 레이어들 보여주고, 이 레이어도 라벨따라서 적용되있도록. 즉 LO로해두면
  /// 출력 셀 리스트에서 다른 셀 off했던 신경안쓰고 색라벨 고른 초기상태처럼
  /// LO인레이어들 다 on」. Separate from [layerOverrides] and [skippedCels]:
  /// what the cels hold and what the film holds are two questions, and the
  /// cels' answers do not move the film's. ↩️The film drew the rows the
  /// canvas showed.
  final Map<LayerId, bool> filmLayers;

  /// The row picked to number a stack's cels, by the stack's base — where
  /// the rules would number them by another (the export's
  /// `exportCelsAxisByTheRules`).
  /// A row exception as a switch is: it makes the label button read
  /// 「커스텀」, and a filter press drops it.
  ///
  /// 🗣️H89 (유저 2026-11-26): 「출력창 셀탭 기준레이어 바꿀수있게」 — Q1
  /// 「눌러 고르기 + 기본값도 고침」: the attach column's 「기준」 seat
  /// picks.
  final Map<LayerId, LayerId> axisPicks;

  bool get isEmpty =>
      layerOverrides.isEmpty &&
      skippedCels.isEmpty &&
      directionOver.isEmpty &&
      cameraOver.isEmpty &&
      guidesOver.isEmpty &&
      skippedPages.isEmpty &&
      offRows.isEmpty &&
      offDocuments.isEmpty &&
      filmLayers.isEmpty &&
      axisPicks.isEmpty;

  /// Whether a LAYER of this cut answers by hand rather than by the rules —
  /// what makes the label button read 「커스텀」. A file turned off is no
  /// answer to the rules' question (export-four-tabs ③).
  bool get hasRowExceptions =>
      layerOverrides.isNotEmpty || axisPicks.isNotEmpty;

  /// Whether this cut has left its rules: a row answered by hand, or a file
  /// or a row of them turned off — what [backOnTheRules] undoes.
  bool get leavesTheRules =>
      hasRowExceptions ||
      skippedCels.isNotEmpty ||
      skippedPages.isNotEmpty ||
      offRows.isNotEmpty ||
      offDocuments.isNotEmpty ||
      filmLayers.isNotEmpty;

  /// This delta with what the hand did changed.
  ExportCelsCutDelta _with({
    Map<LayerId, bool>? layerOverrides,
    Set<ExportCelRef>? skippedCels,
    Set<ExportDirectionOver>? directionOver,
    Set<ExportCelRef>? cameraOver,
    Set<ExportCelRef>? guidesOver,
    Set<ExportDocumentPage>? skippedPages,
    Set<LayerId>? offRows,
    Set<ExportCelKind>? offDocuments,
    Map<LayerId, bool>? filmLayers,
    Map<LayerId, LayerId>? axisPicks,
  }) => ExportCelsCutDelta(
    layerOverrides: layerOverrides ?? this.layerOverrides,
    skippedCels: skippedCels ?? this.skippedCels,
    directionOver: directionOver ?? this.directionOver,
    cameraOver: cameraOver ?? this.cameraOver,
    guidesOver: guidesOver ?? this.guidesOver,
    skippedPages: skippedPages ?? this.skippedPages,
    offRows: offRows ?? this.offRows,
    offDocuments: offDocuments ?? this.offDocuments,
    filmLayers: filmLayers ?? this.filmLayers,
    axisPicks: axisPicks ?? this.axisPicks,
  );

  ExportCelsCutDelta withLayerOverride(LayerId id, bool? include) {
    final next = Map<LayerId, bool>.from(layerOverrides);
    if (include == null) {
      next.remove(id);
    } else {
      next[id] = include;
    }
    return _with(layerOverrides: next);
  }

  /// This delta with [axis] numbering the cels of the stack [base] heads,
  /// or ([axis] null) left to the rules.
  ExportCelsCutDelta withAxisPick(LayerId base, LayerId? axis) {
    final next = Map<LayerId, LayerId>.from(axisPicks);
    if (axis == null) {
      next.remove(base);
    } else {
      next[base] = axis;
    }
    return _with(axisPicks: next);
  }

  /// This delta with [id] put into the cut's film, taken out of it, or
  /// ([include] null) left to the rules.
  ExportCelsCutDelta withFilmLayer(LayerId id, bool? include) {
    final next = Map<LayerId, bool>.from(filmLayers);
    if (include == null) {
      next.remove(id);
    } else {
      next[id] = include;
    }
    return _with(filmLayers: next);
  }

  /// This delta with [cel] turned off, or back on.
  ExportCelsCutDelta withCelSkipped(ExportCelRef cel, bool skipped) =>
      _with(skippedCels: _held(skippedCels, cel, skipped));

  /// This delta with [page] turned off, or back on.
  ExportCelsCutDelta withPageSkipped(ExportDocumentPage page, bool skipped) =>
      _with(skippedPages: _held(skippedPages, page, skipped));

  /// This delta with the switch of the row [base] heads off, or back on.
  ExportCelsCutDelta withRowOff(LayerId base, bool off) =>
      _with(offRows: _held(offRows, base, off));

  /// This delta with the switch of [document]'s row off, or back on.
  ExportCelsCutDelta withDocumentOff(ExportCelKind document, bool off) =>
      _with(offDocuments: _held(offDocuments, document, off));

  /// The directions laid over [cel].
  Set<ExportCelRef> directionsOver(ExportCelRef cel) => {
    for (final laid in directionOver)
      if (laid.cel == cel) laid.direction,
  };

  /// This delta with [direction] laid over [cel], or taken off it.
  ExportCelsCutDelta withDirectionOver(
    ExportCelRef cel,
    ExportCelRef direction,
    bool laid,
  ) => _with(
    directionOver: _held(directionOver, (cel: cel, direction: direction), laid),
  );

  /// This delta with the camera's work laid over [cel], or taken off it.
  ExportCelsCutDelta withCameraOver(ExportCelRef cel, bool laid) =>
      _with(cameraOver: _held(cameraOver, cel, laid));

  /// This delta with the cut's guides laid over [cel], or taken off it.
  ExportCelsCutDelta withGuidesOver(ExportCelRef cel, bool laid) =>
      _with(guidesOver: _held(guidesOver, cel, laid));

  /// This delta with nothing laid over any drawing.
  ExportCelsCutDelta withNothingLaidOver() => _with(
    directionOver: const {},
    cameraOver: const {},
    guidesOver: const {},
  );

  /// [set] holding [member], or not.
  static Set<T> _held<T>(Set<T> set, T member, bool held) {
    final next = Set<T>.from(set);
    if (held) {
      next.add(member);
    } else {
      next.remove(member);
    }
    return next;
  }

  /// The row exceptions dropped — the cels', the film's ([filmLayers]) and
  /// the picked axes ([axisPicks]) — the rest kept: a filter press
  /// re-applies the rule without touching which files are written.
  ExportCelsCutDelta withoutRowExceptions() => _with(
    layerOverrides: const {},
    filmLayers: const {},
    axisPicks: const {},
  );

  /// Reset: every row back on the rule and every drawing on. What is laid
  /// over a drawing is no answer to a rule, and stays.
  ExportCelsCutDelta backOnTheRules() => ExportCelsCutDelta(
    directionOver: directionOver,
    cameraOver: cameraOver,
    guidesOver: guidesOver,
  );

  static Map<String, dynamic> _refJson(ExportCelRef ref) => {
    'row': ref.row.value,
    'cel': ref.cel.jsonValue,
  };

  static ExportCelRef _refFromJson(Map<String, dynamic> json) => (
    row: theOne(LayerId(json['row'] as String)),
    cel: FrameId.read(json['cel']),
  );

  /// One spelling whatever order the hand worked in, so a saved file does
  /// not change when nothing did.
  static String _order(ExportCelRef ref) =>
      '${ref.row.value}\u0000${ref.cel.spelling}';

  /// [refs] as a file says them, in [_order].
  static List<Map<String, dynamic>> _refsJson(Set<ExportCelRef> refs) => [
    for (final ref
        in refs.toList()..sort((a, b) => _order(a).compareTo(_order(b))))
      _refJson(ref),
  ];

  /// [_refsJson] read back; a file that says none has none.
  static Set<ExportCelRef> _refsFromJson(Object? json) => {
    for (final ref in json as List<dynamic>? ?? const [])
      _refFromJson(ref as Map<String, dynamic>),
  };

  Map<String, dynamic> toJson() => {
    'layerOverrides': {
      for (final entry in layerOverrides.entries)
        entry.key.value: entry.value,
    },
    if (skippedCels.isNotEmpty) 'skippedCels': _refsJson(skippedCels),
    if (axisPicks.isNotEmpty)
      'axisPicks': {
        for (final base
            in axisPicks.keys.toList()
              ..sort((a, b) => a.value.compareTo(b.value)))
          base.value: axisPicks[base]!.value,
      },
    if (filmLayers.isNotEmpty)
      'filmLayers': {
        for (final id
            in filmLayers.keys.toList()
              ..sort((a, b) => a.value.compareTo(b.value)))
          id.value: filmLayers[id],
      },
    if (cameraOver.isNotEmpty) 'cameraOver': _refsJson(cameraOver),
    if (guidesOver.isNotEmpty) 'guidesOver': _refsJson(guidesOver),
    if (skippedPages.isNotEmpty)
      'skippedPages': [
        for (final page
            in skippedPages.toList()..sort(
              (a, b) => a.document != b.document
                  ? a.document.index.compareTo(b.document.index)
                  : a.half != b.half
                  ? (a.half?.index ?? -1).compareTo(b.half?.index ?? -1)
                  : a.page.compareTo(b.page),
            ))
          {
            'document': page.document.jsonValue,
            'page': page.page,
            if (page.half case final half?) 'half': half.jsonValue,
          },
      ],
    if (offRows.isNotEmpty)
      'offRows': [for (final base in offRows) base.value]..sort(),
    if (offDocuments.isNotEmpty)
      'offDocuments': [
        for (final kind in ExportCelKind.values)
          if (offDocuments.contains(kind)) kind.jsonValue,
      ],
    if (directionOver.isNotEmpty)
      'directionOver': [
        for (final laid
            in directionOver.toList()..sort(
              (a, b) => '${_order(a.cel)}\u0000${_order(a.direction)}'
                  .compareTo('${_order(b.cel)}\u0000${_order(b.direction)}'),
            ))
          {'on': _refJson(laid.cel), 'lay': _refJson(laid.direction)},
      ],
  };

  static ExportCelsCutDelta fromJson(Map<String, dynamic> json) {
    final raw = json['layerOverrides'] as Map<String, dynamic>? ?? const {};
    final over = json['directionOver'] as List<dynamic>? ?? const [];
    final pages = json['skippedPages'] as List<dynamic>? ?? const [];
    final film = json['filmLayers'] as Map<String, dynamic>? ?? const {};
    final picks = json['axisPicks'] as Map<String, dynamic>? ?? const {};
    return ExportCelsCutDelta(
      axisPicks: {
        for (final entry in picks.entries)
          theOne(LayerId(entry.key)): theOne(
            LayerId(entry.value as String),
          ),
      },
      skippedPages: {
        for (final page in pages.cast<Map<String, dynamic>>())
          if (ExportCelKind.fromJson(page['document']) case final document?)
            (
              document: document,
              page: (page['page'] as num).toInt(),
              half: XdtsSheetHalf.fromJson(page['half']),
            ),
      },
      offRows: {
        for (final base in json['offRows'] as List<dynamic>? ?? const [])
          theOne(LayerId(base as String)),
      },
      offDocuments: {
        for (final kind in json['offDocuments'] as List<dynamic>? ?? const [])
          ?ExportCelKind.fromJson(kind),
      },
      layerOverrides: {
        for (final entry in raw.entries)
          theOne(LayerId(entry.key)): entry.value as bool,
      },
      skippedCels: _refsFromJson(json['skippedCels']),
      filmLayers: {
        for (final entry in film.entries)
          theOne(LayerId(entry.key)): entry.value as bool,
      },
      cameraOver: _refsFromJson(json['cameraOver']),
      guidesOver: _refsFromJson(json['guidesOver']),
      directionOver: {
        for (final laid in over.cast<Map<String, dynamic>>())
          (
            cel: _refFromJson(laid['on'] as Map<String, dynamic>),
            direction: _refFromJson(laid['lay'] as Map<String, dynamic>),
          ),
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExportCelsCutDelta &&
          mapEquals(other.layerOverrides, layerOverrides) &&
          setEquals(other.skippedCels, skippedCels) &&
          setEquals(other.directionOver, directionOver) &&
          setEquals(other.cameraOver, cameraOver) &&
          setEquals(other.guidesOver, guidesOver) &&
          setEquals(other.skippedPages, skippedPages) &&
          setEquals(other.offRows, offRows) &&
          setEquals(other.offDocuments, offDocuments) &&
          mapEquals(other.filmLayers, filmLayers) &&
          mapEquals(other.axisPicks, axisPicks);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered([
      for (final entry in layerOverrides.entries)
        Object.hash(entry.key, entry.value),
    ]),
    Object.hashAllUnordered(skippedCels),
    Object.hashAllUnordered(directionOver),
    Object.hashAllUnordered(cameraOver),
    Object.hashAllUnordered(guidesOver),
    Object.hashAllUnordered(skippedPages),
    Object.hashAllUnordered(offRows),
    Object.hashAllUnordered(offDocuments),
    Object.hashAllUnordered([
      for (final entry in filmLayers.entries)
        Object.hash(entry.key, entry.value),
    ]),
    Object.hashAllUnordered([
      for (final entry in axisPicks.entries)
        Object.hash(entry.key, entry.value),
    ]),
  );
}

/// PROJECT-side export state (v10: 컷 체크=프로젝트 저장): which cuts the
/// Cels/Timesheet project scope excludes, and each cut's Cels delta.
/// Project data — it travels with the film — but not a document edit:
/// writes go through the repository directly with no history entry
/// (the visibility-toggle precedent).
class ExportProjectOverrides {
  ExportProjectOverrides({
    Set<CutId> excludedCutIds = const {},
    Map<CutId, ExportCelsCutDelta> celsCutDeltas = const {},
  }) : excludedCutIds = frozenSet(excludedCutIds),
       celsCutDeltas = frozenMapOrSame(celsCutDeltas, {
         for (final entry in celsCutDeltas.entries)
           if (!entry.value.isEmpty) entry.key: entry.value,
       });

  static final ExportProjectOverrides empty = ExportProjectOverrides();

  final Set<CutId> excludedCutIds;
  final Map<CutId, ExportCelsCutDelta> celsCutDeltas;

  bool get isEmpty => excludedCutIds.isEmpty && celsCutDeltas.isEmpty;
  bool get isNotEmpty => !isEmpty;

  bool cutIncluded(CutId id) => !excludedCutIds.contains(id);

  ExportCelsCutDelta? deltaFor(CutId id) => celsCutDeltas[id];

  ExportProjectOverrides withCutIncluded(CutId id, bool included) {
    final next = Set<CutId>.from(excludedCutIds);
    if (included) {
      next.remove(id);
    } else {
      next.add(id);
    }
    return ExportProjectOverrides(
      excludedCutIds: next,
      celsCutDeltas: celsCutDeltas,
    );
  }

  /// All cuts back in scope (the All button's reset semantics).
  ExportProjectOverrides withAllCutsIncluded() =>
      ExportProjectOverrides(celsCutDeltas: celsCutDeltas);

  ExportProjectOverrides withCelsDelta(CutId id, ExportCelsCutDelta? delta) {
    final next = Map<CutId, ExportCelsCutDelta>.from(celsCutDeltas);
    if (delta == null || delta.isEmpty) {
      next.remove(id);
    } else {
      next[id] = delta;
    }
    return ExportProjectOverrides(
      excludedCutIds: excludedCutIds,
      celsCutDeltas: next,
    );
  }

  /// These with nothing laid over any drawing of any cut — as a tab that
  /// offers to lay nothing plans its cels.
  ExportProjectOverrides withNothingLaidOver() => ExportProjectOverrides(
    excludedCutIds: excludedCutIds,
    celsCutDeltas: {
      for (final entry in celsCutDeltas.entries)
        entry.key: entry.value.withNothingLaidOver(),
    },
  );

  Map<String, dynamic> toJson() => {
    if (excludedCutIds.isNotEmpty)
      'excludedCuts': [for (final id in excludedCutIds) id.value]..sort(),
    if (celsCutDeltas.isNotEmpty)
      'celsCutDeltas': {
        for (final entry in celsCutDeltas.entries)
          entry.key.value: entry.value.toJson(),
      },
  };

  static ExportProjectOverrides fromJson(Map<String, dynamic> json) {
    final excluded = json['excludedCuts'] as List<dynamic>? ?? const [];
    final deltas = json['celsCutDeltas'] as Map<String, dynamic>? ?? const {};
    return ExportProjectOverrides(
      excludedCutIds: {
        for (final id in excluded) theOne(CutId(id as String)),
      },
      celsCutDeltas: {
        for (final entry in deltas.entries)
          theOne(CutId(entry.key)): ExportCelsCutDelta.fromJson(
            entry.value as Map<String, dynamic>,
          ),
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExportProjectOverrides &&
          setEquals(other.excludedCutIds, excludedCutIds) &&
          mapEquals(other.celsCutDeltas, celsCutDeltas);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(excludedCutIds),
    Object.hashAllUnordered([
      for (final entry in celsCutDeltas.entries)
        Object.hash(entry.key, entry.value),
    ]),
  );
}
