import '../core/read_each_once.dart';
import '../core/run_count.dart';
import 'layer_id.dart';

/// A drawing's id: a number of the run's count for every drawing the app
/// makes, a small record for one named after something else (a mirror, a
/// movie cel, a span, a folder band, a box or a page of ink), a name for the
/// few the app calls by one — and at run time nothing around any of them.
///
/// ↩️It was a `StringId` from the first model (06-02): an object around a
/// 43-character string, so every drawing held three objects for its id —
/// 277,125 drawings in the 1500-cut file (card
/// a-drawing-is-three-objects-on-the-dart-heap; 유저 2026-12-03, -Q1 「B+C
/// 한 라운드」). As an extension type it is its number, its record or its
/// string while the app runs, and equality is theirs.
///
/// ↩️A drawing named after something else was a string that joined what it
/// was named after (`attach-mirror-<row>-<base>`, `<held>@m<n>`,
/// `envelope-<cut>-<box>` …), and the readers that needed its parts cut
/// them back out. Each family is a record now, its fields named for it, so
/// two families never equal and nothing is cut out of a string (유저
/// 2026-12-03, -Q2 「가족을 값 레코드로」).
///
/// ⚠️What the wrapper's runtime type also said — `FrameId('a') !=
/// LayerId('a')` — still holds (a `StringId` equals only a `StringId`, a
/// String only a String), but a named drawing id now equals a plain String
/// of its name. Kept apart by the static types only: a table keyed by
/// `Object` that held both would take them for one key — only the one
/// read's set does ([theOne]), where one spelling is one string anyway
/// (12-03).
extension type const FrameId._(Object value) implements Object {
  /// A drawing the app calls by [name] — a fixed one, a block's handwriting,
  /// or a test's.
  const FrameId(String name) : this._(name);

  /// The next drawing id of the run ([countInRun]) — one no project open
  /// in it holds, and none an undo hands back.
  FrameId.minted() : this._(countInRun());

  /// The picture a synced attach row shows of [base], minted under the row
  /// [under] (`attachedMirrorCelId`).
  FrameId.mirror({required LayerId under, required FrameId base})
    : this._((mirrorUnder: under, base: base));

  /// The picture of a movie kept as a reference [elapsed] project frames
  /// into the movie the cel [held] holds (`MovieCel`).
  FrameId.movieCel({required FrameId held, required int elapsed})
    : this._((held: held, elapsed: elapsed));

  /// The cel a direction row's span starting at [start] lays down on the
  /// row [row]; [step] counts past the ones the row already uses, from 1.
  FrameId.span({required LayerId row, required int start, required int step})
    : this._((spanRow: row, start: start, step: step));

  /// The cell a folder's band shows at [start] — a cel of no row, that
  /// only paints.
  FrameId.band({required LayerId folder, required int start})
    : this._((bandOf: folder, start: start));

  /// One box of an envelope — its handwriting's (`envelopeInkBoxKey`).
  FrameId.envelopeBox(String box) : this._((envelopeBox: box));

  /// One page of a timesheet — its handwriting's (`timesheetInkPageKey`).
  FrameId.sheetPage(int page) : this._((sheetPage: page));

  /// [read] as a file holds a drawing's id: a number, which the run then
  /// counts past ([countedPast]), or a spelling ([FrameId.spelling]) — a
  /// name held once by the read under way ([theOne]), or a family's record.
  factory FrameId.read(Object? read) => switch (read) {
    final int count => FrameId._(countedPast(count)),
    final String spelling when spelling.startsWith(_mark) => _ofMarked(
      spelling,
    ),
    final String spelling => FrameId(theOne(spelling)),
    _ => throw const FormatException(
      'A drawing id is a number or a spelling.',
    ),
  };

  factory FrameId.fromJson(Map<String, dynamic> json) =>
      FrameId.read(json['value']);

  Map<String, dynamic> toJson() => {'value': jsonValue};

  /// The id as a file's JSON holds it: a number as a number, anything else
  /// as its [spelling] — read back by [FrameId.read].
  Object get jsonValue => value is int ? value : spelling;

  /// The id as one string that spells it back ([FrameId.read]): where ids
  /// are joined into one name — a cel's entry and its head, a mirror's.
  ///
  /// A name is itself. Anything else begins with [_mark], a character no
  /// name the app gives holds — then the number, or a family's letter and
  /// its fields, each after [_field]; a field that is an id comes last, so
  /// it may hold fields of its own. The one name that begins with it is a
  /// family's this build has no word for, kept as its spelling
  /// ([FrameId.read]).
  String get spelling => switch (value) {
    final String name => name,
    final int count => '$_mark$count',
    (mirrorUnder: final LayerId under, base: final Object base) => _marked(
      'm',
      [under.value, FrameId._(base).spelling],
    ),
    (held: final Object held, elapsed: final int elapsed) => _marked('c', [
      '$elapsed',
      FrameId._(held).spelling,
    ]),
    (
      spanRow: final LayerId row,
      start: final int start,
      step: final int step,
    ) =>
      _marked('s', [row.value, '$start', '$step']),
    (bandOf: final LayerId folder, start: final int start) => _marked('b', [
      folder.value,
      '$start',
    ]),
    (envelopeBox: final String box) => _marked('e', [box]),
    (sheetPage: final int page) => _marked('p', ['$page']),
    _ => throw StateError('A drawing id is of no family.'),
  };

  /// The row and the base where this is a mirror ([FrameId.mirror]); null
  /// otherwise.
  ({LayerId mirrorUnder, FrameId base})? get mirror => switch (value) {
    final ({LayerId mirrorUnder, FrameId base}) mirror => mirror,
    _ => null,
  };

  /// The held cel and the position where this is a movie cel
  /// ([FrameId.movieCel]); null otherwise.
  ({FrameId held, int elapsed})? get movieCel => switch (value) {
    final ({FrameId held, int elapsed}) cel => cel,
    _ => null,
  };

  /// The box where this is an envelope's ([FrameId.envelopeBox]); null
  /// otherwise.
  String? get envelopeBox => switch (value) {
    (envelopeBox: final String box) => box,
    _ => null,
  };

  /// The page where this is a timesheet's ([FrameId.sheetPage]); null
  /// otherwise.
  int? get sheetPage => switch (value) {
    (sheetPage: final int page) => page,
    _ => null,
  };
}

/// A picture's name: what the stores keep one under, inside its row
/// (`BrushFrameKey`), and what a canvas, a tile and a composite's signature
/// call it by.
///
/// 🗣️A cel holds layers of its own (유저 2026-12-29, card
/// a-cel-holds-layers-of-its-own), each with a picture — so 「which cel」 and
/// 「where is its picture」 are two questions, and a key takes no cel's id:
/// which of the cel's pictures is meant is said where the key is made
/// (`cel_pictures.dart`). ↩️One [FrameId] answered both.
///
/// A cel's first picture is named by the cel itself: a cel of one picture
/// holds nothing more for it, and a file names it as it always did.
extension type const PictureId._(Object value) implements Object {
  /// The picture [cel] is born with.
  const PictureId.first(FrameId cel) : this._(cel);

  /// The picture of [cel]'s layer [number] (`CelLayer.number`) — the cel's
  /// name and which of its layers it is, so that a cel copied under a new
  /// name names pictures of its own ([of]).
  PictureId.at(FrameId cel, int number)
    : this._(number == 1 ? cel : (pictureOf: cel, number: number));

  /// [read] as a picture is spelled ([spelling]).
  factory PictureId.read(Object? read) => switch (read) {
    final String spelling when spelling.startsWith(_layerMark) => _ofLayer(
      spelling.substring(_layerMark.length),
    ),
    _ => PictureId.first(FrameId.read(read)),
  };

  /// The cel this is a picture of.
  FrameId get cel => switch (value) {
    (pictureOf: final Object cel, number: int _) => FrameId._(cel),
    _ => FrameId._(value),
  };

  /// Which of its cel's layers this is the picture of.
  int get number => switch (value) {
    (pictureOf: Object _, number: final int number) => number,
    _ => 1,
  };

  /// The picture [copy], a copy of this one's cel, holds in its place.
  PictureId of(FrameId copy) => PictureId.at(copy, number);

  /// The name as one string that spells it back ([PictureId.read]): a cel's
  /// first picture's is the cel's own.
  String get spelling => switch (value) {
    (pictureOf: final Object cel, number: final int number) =>
      '$_layerMark$number$_field${FrameId._(cel).spelling}',
    _ => cel.spelling,
  };

  static PictureId _ofLayer(String rest) {
    final end = rest.indexOf(_field);
    final number = end < 0 ? null : int.tryParse(rest.substring(0, end));
    if (number == null) {
      throw const FormatException('A picture name is missing its number.');
    }
    return PictureId.at(
      FrameId.read(rest.substring(end + _field.length)),
      number,
    );
  }
}

/// What begins every [FrameId.spelling] that is not a name.
const String _mark = '\u0001';

/// What stands before each field of a family's [FrameId.spelling].
const String _field = '\u001f';

/// What begins the spelling of a picture past its cel's first
/// ([PictureId.spelling]): a family of pictures, and of no drawing's.
const String _layerMark = '${_mark}i$_field';

String _marked(String family, List<String> fields) =>
    '$_mark$family$_field${fields.join(_field)}';

/// The id [spelling] spells, which begins with [_mark].
FrameId _ofMarked(String spelling) {
  final family = spelling.length > 1 ? spelling[1] : '';
  if (int.tryParse(family) != null) {
    return FrameId.read(int.parse(spelling.substring(_mark.length)));
  }
  if (spelling.length < 3 || spelling[2] != _field) {
    throw FormatException('Not a drawing id: ${spelling.length} characters');
  }
  final rest = spelling.substring(3);
  // The last field takes the rest: it may be an id with fields of its own.
  List<String> fields(int count) {
    final split = rest.split(_field);
    if (split.length < count) {
      throw const FormatException('A drawing id is missing a field.');
    }
    return [...split.take(count - 1), split.skip(count - 1).join(_field)];
  }

  int number(String field) =>
      int.tryParse(field) ??
      (throw const FormatException('A drawing id field is not a number.'));
  LayerId row(String field) => theOne(LayerId(field));
  FrameId record() {
    switch (family) {
      case 'm':
        final [under, base] = fields(2);
        return FrameId.mirror(under: row(under), base: FrameId.read(base));
      case 'c':
        final [elapsed, held] = fields(2);
        return FrameId.movieCel(
          held: FrameId.read(held),
          elapsed: number(elapsed),
        );
      case 's':
        final [spanRow, start, step] = fields(3);
        return FrameId.span(
          row: row(spanRow),
          start: number(start),
          step: number(step),
        );
      case 'b':
        final [folder, start] = fields(2);
        return FrameId.band(folder: row(folder), start: number(start));
      case 'e':
        return FrameId.envelopeBox(theOne(rest));
      case 'p':
        return FrameId.sheetPage(number(rest));
    }
    // A family this build has no word for — a newer Anicel's: the drawing
    // is named by its spelling, which every block, cel and link that names
    // it spells alike, and is written back so ([spelling]). Left out, it
    // would take each of them with it (🗣️유저 12-10, card
    // files-open-across-versions-from-the-public-release -Q3: 「못 불러온
    // 항목도 남긴다」). ↩️It was refused, and the whole file with it.
    return FrameId(spelling);
  }

  // 🔬One record for each equal family the read meets, as one string for
  // each equal name: a mirror is named by its drawing, the link that
  // follows its base and its cel's head, and each was a record of its own —
  // S5_BA's 431 mirrors held 1,132 records, which ate what dropping their
  // strings saved (12-03).
  return theOne(record());
}
