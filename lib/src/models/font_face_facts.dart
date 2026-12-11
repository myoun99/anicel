/// WHAT A FONT FILE SAYS OF ITSELF — the little of it this app reads: the
/// family it belongs to, which of the family's faces it is, and what its
/// maker wrote about putting it inside documents (R9-rest, the text tool's
/// faces).
class FontFaceFacts {
  const FontFaceFacts({
    required this.family,
    required this.weight,
    required this.italic,
    required this.fsType,
  });

  factory FontFaceFacts.fromJson(Map<String, dynamic> json) => FontFaceFacts(
    family: json['family'] as String,
    weight: json['weight'] as int,
    italic: json['italic'] as bool,
    fsType: json['fsType'] as int?,
  );

  /// The family's name as the file gives it (its English one, where it has
  /// one) — what a letter's style is written with
  /// (`TextLetterStyle.fontFamily`), so the same word on every machine that
  /// reads the same file.
  final String family;

  /// The face's weight class, 1–1000: 400 is a regular, 700 a bold.
  final int weight;
  final bool italic;

  /// The maker's word on embedding — the `fsType` of the file's OS/2 table —
  /// or null when the file carries no such table and so says nothing.
  final int? fsType;

  /// Whether the file may ride INSIDE A DOCUMENT THAT IS STILL EDITED, which
  /// is what a project is.
  ///
  /// 🗣️유저 2026-10-06 (R9-rest-Q1, of three answers — put every imported
  /// font in the project / refuse the ones that forbid it / keep those on
  /// this device alone): 「그럼 a로 가자. 폰트별로 그런게 있는건 처음알았네.
  /// 프로들이 하는 방식대로하자고」 — a font whose maker forbids it is
  /// registered on this device and never written into a project.
  ///
  /// The font format's own rule (OpenType, OS/2 `fsType`): the low four bits
  /// are the licence — none set is INSTALLABLE, 8 is EDITABLE, 4 is preview
  /// and print only (a document nobody edits), 2 is restricted — and where a
  /// file sets several, the least restrictive holds. 0x0200 allows bitmaps
  /// of the font alone, which a project that carries the file would not be.
  ///
  /// ⚠️The lowest bit is RESERVED in that format, and a file that sets it
  /// alone (this machine's `TTSNOTE.TTF` says 1) has said something the
  /// format gives no meaning to. It is read as no permission, not as none
  /// needed.
  ///
  /// ⚠️A file with NO OS/2 table gives no permission, and is read as having
  /// given none (measured 2026-10-06 on this machine's 414 font files: every
  /// one carried the table, so this is a rule for files nobody has shown
  /// yet — it errs towards the maker).
  bool get ridesInEditedDocuments => _allows(_editable);

  /// Whether the file may ride inside a document NOBODY EDITS — a PDF,
  /// which is what the conte prints to.
  ///
  /// 🗣️I-215-Q1 (유저 2026-12-10, of four answers): 「①은 글꼴 파일을 통째로
  /// 넣고, ②만 앱 글꼴 + 경고」 — a font whose maker forbids it is printed
  /// in the app's faces, and says so, as professional tools leave it out.
  ///
  /// The same `fsType` [ridesInEditedDocuments] reads, by the same rule:
  /// here preview and print (4) is enough, restricted (2) alone is not, a
  /// file that allows bitmaps only (0x0200) gives a PDF no outlines, and a
  /// file that says nothing — or only the reserved bit — gives none.
  bool get ridesInPrintedDocuments => _allows(_editable | _printable);

  /// Whether `fsType` lets the file ride in a document — its licence bits
  /// none (installable), or one of [enough] set: the format's one rule
  /// both kinds of document are read by, each with what is enough for it.
  bool _allows(int enough) {
    final said = fsType;
    if (said == null || said & _bitmapsOnly != 0) {
      return false;
    }
    final licence = said & _licenceBits;
    return licence == 0 || licence & enough != 0;
  }

  /// Whether the file may ride only WHOLE (0x0100, no subsetting): a
  /// document that carries it carries every glyph of it.
  bool get ridesOnlyWhole => (fsType ?? 0) & _noSubsetting != 0;

  static const int _licenceBits = 0x000F;
  static const int _printable = 0x0004;
  static const int _editable = 0x0008;
  static const int _noSubsetting = 0x0100;
  static const int _bitmapsOnly = 0x0200;

  /// Whether [other] is this face of this family — the same seat in it, so
  /// a file of it brought again takes the place of the one that was there.
  bool isSameFaceAs(FontFaceFacts other) =>
      family == other.family &&
      weight == other.weight &&
      italic == other.italic;

  Map<String, dynamic> toJson() => {
    'family': family,
    'weight': weight,
    'italic': italic,
    'fsType': fsType,
  };

  @override
  bool operator ==(Object other) =>
      other is FontFaceFacts &&
      isSameFaceAs(other) &&
      fsType == other.fsType;

  @override
  int get hashCode => Object.hash(family, weight, italic, fsType);

  @override
  String toString() =>
      'FontFaceFacts($family, $weight${italic ? ' italic' : ''}, '
      'fsType: $fsType)';
}

/// WHERE A FACE DRAWS ITS LINES — the one under its letters and the one
/// through them — as its file says, in ems of its size: how far from the
/// baseline each line's CENTRE is, and how thick each is.
///
/// 🔬THE CENTRE, NOT THE TOP (measured 2026-10-18 against the engine's own
/// decoration, BIZ UDPGothic and 나눔고딕 at 100 and at 37): the engine
/// draws each line centred on the file's number — `post.underlinePosition`
/// under the baseline, `OS/2.yStrikeoutPosition` over it — though the
/// format calls both the top of the stroke. Read as the engine reads them,
/// a line falls where the engine itself would draw it in that face.
class FontLines {
  const FontLines({
    required this.underline,
    required this.underlineThickness,
    required this.strikethrough,
    required this.strikethroughThickness,
  });

  /// How far UNDER the baseline the underline's centre is.
  final double underline;
  final double underlineThickness;

  /// How far OVER the baseline the strikethrough's centre is.
  final double strikethrough;
  final double strikethroughThickness;

  @override
  bool operator ==(Object other) =>
      other is FontLines &&
      other.underline == underline &&
      other.underlineThickness == underlineThickness &&
      other.strikethrough == strikethrough &&
      other.strikethroughThickness == strikethroughThickness;

  @override
  int get hashCode => Object.hash(
    underline,
    underlineThickness,
    strikethrough,
    strikethroughThickness,
  );

  @override
  String toString() =>
      'FontLines(under $underline, $underlineThickness thick; through '
      '$strikethrough, $strikethroughThickness thick)';
}
