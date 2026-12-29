import '../core/collection_equality.dart';
import 'conte/conte_camera_room.dart';
import 'conte/conte_sheet_form.dart';
import 'conte/conte_words_size.dart';
import 'envelope/cut_envelope_presets.dart';
import 'layer_mark.dart';

/// The paper form's header boxes, in printing order — the episode number
/// (話数 / Ep.no) leads like the real reference sheets (R7-⑥), then Title,
/// Cut, Duration, Name and Page; SCENE is the user-requested addition
/// slotted after the title. Any box can be hidden per project via
/// [TimesheetInfo.hiddenFields].
enum TimesheetHeaderField { episode, title, scene, cut, time, name, sheet }

/// The work's words every paper form prints — its title (the project's
/// name while it has none), its episode (話数), who does the conte — plus
/// how the timesheet prints its header. Project-level: every cut's sheets
/// share it.
///
/// ⛔No scene: 유저 09-25 「씬은 작품설정에선 필요없어. 1500컷을 작업한다치면
/// 콘티패널 내에서 컷들을 하나로 묶어서 씬/파트 이렇게 묶게할예정」 — a scene
/// belongs to a group of cuts, not to the work: for now to each cut
/// (`CutMetadata.scene`, 유저 2026-10-28 F-291 「즉 컷마다 개별적임」).
/// ⛔No artist of its own: a sheet's 作業者 is a stage's worker on the CUT
/// (`sheetArtistMark`). ↩️It was the 원화 worker in the work's [staff]
/// (유저 09-25 「작품설정 작업자랑 원화랑 겹치니까 타임시트든 뭐든 스태프의
/// 원화 이름 인식하게하고」) until the stages other than the conte became
/// each cut's (F-291-Q1, 2026-10-08).
class TimesheetInfo {
  const TimesheetInfo({
    this.title = '',
    this.episode = '',
    this.hiddenFields = const {},
    this.exposureBarThreshold,
    this.cellExposureBarThreshold = defaultCellExposureBarThreshold,
    this.staff = const {},
    this.logoAssetPath,
    this.coverImagePath,
    this.envelopeFormId = CutEnvelopePresets.analogId,
    this.conteCover = true,
    this.conteBlankPage = true,
    this.conteForm = ConteSheetForm.analog,
    this.conteOutlined = true,
    this.conteFixedText = true,
    this.conteCameraRoom = ConteCameraRoom.standard,
    this.conteWordsSize = conteCellTextSize,
    this.conteFontFamily,
    this.sheetFixedText = true,
    this.sheetBookNamesShortened = true,
    this.sheetLogo = false,
  });

  static const TimesheetInfo empty = TimesheetInfo();

  /// The industry-standard hold length the exposure bar option suggests.
  static const int defaultExposureBarThreshold = 3;

  /// The CELL block's stretch line: on, from the comma after the first
  /// (유저 2026-10-21, F-430: 「셀란은 기본 있음, 1코마」).
  static const int defaultCellExposureBarThreshold = 1;

  final String title;
  final String episode;

  /// The title the work goes by: its own, or [projectName] — the project's
  /// name — while it has none. What every paper form prints, and what an
  /// export of the whole is named after.
  String titleOr(String projectName) => title.isEmpty ? projectName : title;

  /// Header boxes the form does NOT print; everything else stays visible.
  final Set<TimesheetHeaderField> hiddenFields;

  /// The ACTION columns' stretch line ('1 ─ ─ ─' down a run): null = never
  /// drawn (the default — 유저 2026-10-21, F-430: 「액션은 늘림선 기본
  /// 없음」); N = drawn only down runs longer than N commas, from the cell
  /// after the run's head (🗣️F-647 ①, 유저 2026-12-04: 「이 프레임의 코마가
  /// 3코마를 넘어가는 프레임이라면 바로 다음칸부터」; ↩️from the (N+1)th
  /// comma until then) — a held drawing's, or the empty run past an ×
  /// (「x부분 이후도 늘림선 긋는것임. 진짜 어디던 긋는느낌」).
  final int? exposureBarThreshold;

  /// The CELL columns' stretch line, by the same law and set apart from
  /// the ACTION columns' (F-430: 「액션란이랑 셀란 늘림선 따로따로
  /// 적용가능하게」) — on by default ([defaultCellExposureBarThreshold]).
  /// ↩️One threshold drew both blocks until then.
  final int? cellExposureBarThreshold;

  /// Who does the conte's work — its worker and its corrections, the stages
  /// the work keeps ([StaffHolder.work]; every other stage is the cut's,
  /// `CutMetadata.staff`) — keyed by the label's [LayerMark.keySlug]: the
  /// conte is `conte`, its 감독 `conte-director`.
  ///
  /// 🚨★★★ONE VOCABULARY, THE COLOUR LABELS. 유저 09-25: 「이런 스태프는
  /// 색라벨에 자세하게 나와있으니 그거 기반으로」, grouped 「공정별 묶음 —
  /// 작업자 + 그 공정의 수정 담당」 (답 staff-roles-from-labels). ↩️The
  /// window wrote the process keys while the envelope read a vocabulary of
  /// its own (`genga` · `director` …) — the two sets never met, and no name
  /// ever reached an envelope.
  ///
  /// ⛔NAMES ONLY. A 도장 or a check is made per cut on the envelope itself
  /// (유저 09-25: 「도장이나 체크나 이런거는 그냥 전처럼 컷봉투 내에서
  /// 조작」), so the work's staff carries no stamp.
  final Map<String, String> staff;

  /// The studio logo, as a [MediaAsset] path of kind `image` — the mark a
  /// form prints in its corner. Null prints nothing.
  final String? logoAssetPath;

  /// The conte cover's own picture, a [MediaAsset] path of kind `image`
  /// (유저 답 conte-cover-image: 「표지 그림 칸을 따로」). Null leaves its
  /// place empty.
  final String? coverImagePath;

  /// Which bundled 봉투 form the cut envelope prints — chosen in its panel
  /// and kept with the work (유저 답 sheet-form-choice-home: 「해당 패널에
  /// 지금처럼 두고싶고, 그 상태에서 작품에 저장되도록」). ↩️It was a
  /// workspace value that did not outlive the session.
  final String envelopeFormId;

  /// Whether the conte book opens with its COVER, and whether the cover's
  /// BLANK back follows it (유저 2026-09-25: 「보통 1페이지는 표지,
  /// 2페이지는 인쇄할때 생각해서 빈용지, 3페이지부터 콘티 본 페이지」) —
  /// each put in or taken out in the conte panel's settings and kept with
  /// the work, and an export prints the book the panel shows (유저
  /// 2026-10-02, I-59: 「1페이지 헤더 넣기/빼기, 2페이지 빈용지 넣기빼기.
  /// 위치는 콘티 용지패널의 설정버튼안에. 이게 내보내기시에도 연동」).
  final bool conteCover;
  final bool conteBlankPage;

  /// The form the conte sheet is printed in, and whether its pictures stand
  /// in the silhouette's black — the format window's (유저 2026-10-21,
  /// I-118: 「그리고 서식 옵션으로 공통적용되게 화면에 검은 외곽선
  /// 적용/미적용 버튼」), so the outline is either form's.
  final ConteSheetForm conteForm;
  final bool conteOutlined;

  /// Whether each conte cell writes what the camera does while it is on
  /// over its ACTION words — the format window's (유저 2026-10-12, I-93:
  /// 「고정텍스트 표기할지 안할지 콘티용지패널에 설정할수있도록」), kept with
  /// the work. ⚠️Mine: written unless taken out.
  final bool conteFixedText;

  /// How much of the sheet a cell whose camera moves takes, for every cut
  /// that does not say ([ConteCameraRoom], `CutMetadata.conteCameraRoom`) —
  /// the format window's (I-82-Q1 「서식 전체 + 컷마다 덮어쓰기」).
  final ConteCameraRoom conteCameraRoom;

  /// The size every conte cell writes its ACTION and DIALOGUE words at, in
  /// points on its paper — the format window's (🗣️I-215, 유저 2026-12-10:
  /// 「글자 크기는 내용이랑 대사만 적용하는 동작이도록」).
  final double conteWordsSize;

  /// The family every word on the conte paper is set in — null for the
  /// app's own faces — picked in the format window from the list the text
  /// tool picks from (🗣️I-215, 유저 2026-12-10: 「폰트는 그냥 모든 텍스트에
  /// 적용되고」).
  final String? conteFontFamily;

  /// Whether a timesheet page writes its fixed lines in its memo band, for
  /// every cut that does not say (`CutMetadata.sheetFixedText`) — the format
  /// window's, as [conteFixedText] is the conte's (유저 2026-11-02, F-542).
  final bool sheetFixedText;

  /// Whether a book tag leaves out a name the book before it at its
  /// boundary already wrote (`sheetBookTag`) — the format window's 「북 이름
  /// 생략」, on unless taken off (유저 2026-11-09, F-576: 「필요없는 사람이
  /// 있을수도있으니 타임시트서식에 북 이름 생략? 이런식으로 옵션만들도록.
  /// 기본값은 on」).
  final bool sheetBookNamesShortened;

  /// Whether our own sheet prints the work's logo ([logoAssetPath]) in its
  /// head — the format window's, off unless put in (유저 2026-12-29:
  /// 「우리서식에도 로고 찍을수있게는 하되 딱히 없는걸 기본값으로」). An XDTS
  /// sheet prints it whatever this says, in the viewer's place for it
  /// (I-162-Q5).
  final bool sheetLogo;

  /// The name for [mark]'s work, or empty when nobody is set — so a form
  /// binding never has to null-check.
  String staffNameFor(LayerMark mark) => staff[mark.keySlug] ?? '';

  /// The header boxes the form prints, in printing order.
  List<TimesheetHeaderField> get visibleFields => [
    for (final field in TimesheetHeaderField.values)
      if (!hiddenFields.contains(field)) field,
  ];

  TimesheetInfo copyWith({
    String? title,
    String? episode,
    Set<TimesheetHeaderField>? hiddenFields,
    int? Function()? exposureBarThreshold,
    int? Function()? cellExposureBarThreshold,
    Map<String, String>? staff,
    String? Function()? logoAssetPath,
    String? Function()? coverImagePath,
    String? envelopeFormId,
    bool? conteCover,
    bool? conteBlankPage,
    ConteSheetForm? conteForm,
    bool? conteOutlined,
    bool? conteFixedText,
    ConteCameraRoom? conteCameraRoom,
    double? conteWordsSize,
    String? Function()? conteFontFamily,
    bool? sheetFixedText,
    bool? sheetBookNamesShortened,
    bool? sheetLogo,
  }) {
    return TimesheetInfo(
      title: title ?? this.title,
      episode: episode ?? this.episode,
      hiddenFields: hiddenFields ?? this.hiddenFields,
      exposureBarThreshold: exposureBarThreshold == null
          ? this.exposureBarThreshold
          : exposureBarThreshold(),
      cellExposureBarThreshold: cellExposureBarThreshold == null
          ? this.cellExposureBarThreshold
          : cellExposureBarThreshold(),
      staff: staff ?? this.staff,
      logoAssetPath: logoAssetPath == null
          ? this.logoAssetPath
          : logoAssetPath(),
      coverImagePath: coverImagePath == null
          ? this.coverImagePath
          : coverImagePath(),
      envelopeFormId: envelopeFormId ?? this.envelopeFormId,
      conteCover: conteCover ?? this.conteCover,
      conteBlankPage: conteBlankPage ?? this.conteBlankPage,
      conteForm: conteForm ?? this.conteForm,
      conteOutlined: conteOutlined ?? this.conteOutlined,
      conteFixedText: conteFixedText ?? this.conteFixedText,
      conteCameraRoom: conteCameraRoom ?? this.conteCameraRoom,
      conteWordsSize: conteWordsSize ?? this.conteWordsSize,
      conteFontFamily: conteFontFamily == null
          ? this.conteFontFamily
          : conteFontFamily(),
      sheetFixedText: sheetFixedText ?? this.sheetFixedText,
      sheetBookNamesShortened:
          sheetBookNamesShortened ?? this.sheetBookNamesShortened,
      sheetLogo: sheetLogo ?? this.sheetLogo,
    );
  }

  /// [mark]'s name replaced ([staffWithName]).
  TimesheetInfo withStaffName(LayerMark mark, String name) =>
      copyWith(staff: staffWithName(staff, mark, name));

  Map<String, dynamic> toJson() => {
    'title': title,
    'episode': episode,
    'hiddenFields': [for (final field in hiddenFields) field.name],
    if (exposureBarThreshold != null)
      'exposureBarThreshold': exposureBarThreshold,
    // The CELL block's line is on unless taken off: what is said is the
    // taking off, and a threshold other than its own.
    if (cellExposureBarThreshold == null) 'cellExposureBar': false,
    if (cellExposureBarThreshold case final from?
        when from != defaultCellExposureBarThreshold)
      'cellExposureBarThreshold': from,
    if (staff.isNotEmpty) 'staff': {...staff},
    if (logoAssetPath != null) 'logo': logoAssetPath,
    if (coverImagePath != null) 'cover': coverImagePath,
    if (envelopeFormId != CutEnvelopePresets.analogId)
      'envelopeForm': envelopeFormId,
    if (!conteCover) 'conteCover': false,
    if (!conteBlankPage) 'conteBlankPage': false,
    if (conteForm != ConteSheetForm.analog) 'conteForm': conteForm.name,
    if (!conteOutlined) 'conteOutlined': false,
    if (!conteFixedText) 'conteFixedText': false,
    if (conteCameraRoom != ConteCameraRoom.standard)
      'conteCameraRoom': conteCameraRoom.name,
    if (conteWordsSize != conteCellTextSize) 'conteWordsSize': conteWordsSize,
    if (conteFontFamily != null) 'conteFontFamily': conteFontFamily,
    if (!sheetFixedText) 'sheetFixedText': false,
    if (!sheetBookNamesShortened) 'sheetBookNamesShortened': false,
    if (sheetLogo) 'sheetLogo': true,
  };

  factory TimesheetInfo.fromJson(Map<String, dynamic> json) {
    return TimesheetInfo(
      title: json['title'] as String? ?? '',
      episode: json['episode'] as String? ?? '',
      hiddenFields: {
        // Unknown names (from newer files) drop silently.
        for (final name in json['hiddenFields'] as List<dynamic>? ?? const [])
          for (final field in TimesheetHeaderField.values)
            if (field.name == name) field,
      },
      exposureBarThreshold: json['exposureBarThreshold'] as int?,
      cellExposureBarThreshold: json['cellExposureBar'] == false
          ? null
          : json['cellExposureBarThreshold'] as int? ??
                defaultCellExposureBarThreshold,
      staff: staffFromJson(json['staff']),
      logoAssetPath: json['logo'] as String?,
      coverImagePath: json['cover'] as String?,
      envelopeFormId:
          json['envelopeForm'] as String? ?? CutEnvelopePresets.analogId,
      conteCover: json['conteCover'] as bool? ?? true,
      conteBlankPage: json['conteBlankPage'] as bool? ?? true,
      conteForm: ConteSheetForm.named(json['conteForm']),
      conteOutlined: json['conteOutlined'] as bool? ?? true,
      conteFixedText: json['conteFixedText'] as bool? ?? true,
      sheetFixedText: json['sheetFixedText'] as bool? ?? true,
      sheetBookNamesShortened:
          json['sheetBookNamesShortened'] as bool? ?? true,
      sheetLogo: json['sheetLogo'] as bool? ?? false,
      conteCameraRoom:
          ConteCameraRoom.named(json['conteCameraRoom']) ??
          ConteCameraRoom.standard,
      conteWordsSize:
          (json['conteWordsSize'] as num?)?.toDouble() ?? conteCellTextSize,
      conteFontFamily: json['conteFontFamily'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TimesheetInfo &&
          other.title == title &&
          other.episode == episode &&
          other.exposureBarThreshold == exposureBarThreshold &&
          other.cellExposureBarThreshold == cellExposureBarThreshold &&
          other.logoAssetPath == logoAssetPath &&
          other.coverImagePath == coverImagePath &&
          other.envelopeFormId == envelopeFormId &&
          other.conteCover == conteCover &&
          other.conteBlankPage == conteBlankPage &&
          other.conteForm == conteForm &&
          other.conteOutlined == conteOutlined &&
          other.conteFixedText == conteFixedText &&
          other.conteCameraRoom == conteCameraRoom &&
          other.conteWordsSize == conteWordsSize &&
          other.conteFontFamily == conteFontFamily &&
          other.sheetFixedText == sheetFixedText &&
          other.sheetBookNamesShortened == sheetBookNamesShortened &&
          other.sheetLogo == sheetLogo &&
          mapEquals(other.staff, staff) &&
          other.hiddenFields.length == hiddenFields.length &&
          other.hiddenFields.containsAll(hiddenFields);

  @override
  int get hashCode => Object.hash(
    title,
    episode,
    exposureBarThreshold,
    cellExposureBarThreshold,
    logoAssetPath,
    coverImagePath,
    envelopeFormId,
    conteCover,
    conteBlankPage,
    conteForm,
    conteOutlined,
    conteFixedText,
    conteCameraRoom,
    conteWordsSize,
    conteFontFamily,
    sheetFixedText,
    sheetBookNamesShortened,
    sheetLogo,
    Object.hashAllUnordered(
      staff.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
    Object.hashAllUnordered(hiddenFields),
  );

  @override
  String toString() =>
      'TimesheetInfo(title: $title, episode: $episode, staff: $staff, '
      'hiddenFields: $hiddenFields, '
      'exposureBarThreshold: $exposureBarThreshold, '
      'cellExposureBarThreshold: $cellExposureBarThreshold)';
}

/// A picture of the work its sheets print, taken from its media pool: the
/// company logo and the conte cover's picture — which field keeps it. ONE
/// vocabulary for the window that picks them (작품 설정), the walk that moves
/// them with their file (`projectWithMediaMoved`) and the pool that lists
/// them among a file's uses.
enum WorkPicture {
  logo,
  cover;

  /// The pool path [info] keeps for this picture, or null.
  String? pathIn(TimesheetInfo info) => switch (this) {
    logo => info.logoAssetPath,
    cover => info.coverImagePath,
  };

  /// [info] keeping [path] for this picture — null takes it away.
  TimesheetInfo withPath(TimesheetInfo info, String? path) => switch (this) {
    logo => info.copyWith(logoAssetPath: () => path),
    cover => info.copyWith(coverImagePath: () => path),
  };
}
