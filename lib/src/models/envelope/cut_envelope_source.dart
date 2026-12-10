import '../../core/collection_equality.dart';
import '../cut_id.dart';
import '../layer_mark.dart';
import '../project_frame_rate.dart';
import 'cut_envelope_counts.dart';

/// One CUT line of an envelope: the number as authored and its length.
///
/// A 겸용 envelope carries several — the WIT sheet prints three — so this
/// is a list rather than a single cut.
class CutEnvelopeCutLine {
  const CutEnvelopeCutLine({
    required this.cut,
    required this.name,
    required this.durationFrames,
    required this.fps,
  });

  /// The cut this line prints — the one a name typed into its box renames
  /// (I-127-Q2).
  final CutId cut;

  /// The cut's name VERBATIM. No prefix, no zero padding: the form already
  /// prints `C`, and a cut called `20` prints as `20` (user, 2026-08-06).
  final String name;

  final int durationFrames;
  final int fps;

  int get seconds => durationSecondsAndFrames(durationFrames, fps).seconds;
  int get frames => durationSecondsAndFrames(durationFrames, fps).frames;

  /// The sheet's `초+コマ` reading, when a form wants it in one box.
  String get lengthLabel => secondsPlusFramesLabel(durationFrames, fps);

  /// Equal lines print the same ([CutEnvelopeSource.==]).
  @override
  bool operator ==(Object other) =>
      other is CutEnvelopeCutLine &&
      other.cut == cut &&
      other.name == name &&
      other.durationFrames == durationFrames &&
      other.fps == fps;

  @override
  int get hashCode => Object.hash(cut, name, durationFrames, fps);
}

/// What a cut envelope reads, with no idea where anything will be drawn —
/// the conte sheet's contract, said of envelopes.
class CutEnvelopeSource {
  const CutEnvelopeSource({
    this.title = '',
    this.episode = '',
    this.note = '',
    this.cuts = const [],
    this.cels = const [],
    this.staff = const {},
    this.logoAssetPath,
    this.canvasWidth = 0,
    this.canvasHeight = 0,
    this.cameraWidth = 0,
    this.cameraHeight = 0,
  });

  final String title;
  final String episode;

  /// The cut's Direction memo — the same text the timesheet's memo band
  /// prints.
  final String note;

  /// This envelope's cuts: the active one plus its 겸용 siblings, which is
  /// why an envelope is one sheet even for a shared folder of cuts.
  final List<CutEnvelopeCutLine> cuts;

  /// The 担当 rows, top to bottom.
  final List<CutEnvelopeCelCount> cels;

  /// Who does each stage's work on the cut (`CutMetadata.staff`), keyed by
  /// [LayerMark.keySlug] — the one staff vocabulary, the colour labels'.
  final Map<String, String> staff;
  final String? logoAssetPath;

  final int canvasWidth;
  final int canvasHeight;
  final int cameraWidth;
  final int cameraHeight;

  /// The 計 row, derived rather than stored.
  CutEnvelopeCelCount get total => cutEnvelopeCelTotal(cels);

  /// Equal sources print the same envelope — what the panel hears the
  /// session by (`CutEnvelopeTabHost.printedBy`), so a notify that leaves
  /// what it prints alone reprints none of it.
  @override
  bool operator ==(Object other) =>
      other is CutEnvelopeSource &&
      other.title == title &&
      other.episode == episode &&
      other.note == note &&
      listEquals(other.cuts, cuts) &&
      listEquals(other.cels, cels) &&
      mapEquals(other.staff, staff) &&
      other.logoAssetPath == logoAssetPath &&
      other.canvasWidth == canvasWidth &&
      other.canvasHeight == canvasHeight &&
      other.cameraWidth == cameraWidth &&
      other.cameraHeight == cameraHeight;

  @override
  int get hashCode => Object.hash(
    title,
    episode,
    note,
    Object.hashAll(cuts),
    Object.hashAll(cels),
    staff.length,
    logoAssetPath,
    canvasWidth,
    canvasHeight,
    cameraWidth,
    cameraHeight,
  );
}

final RegExp _token = RegExp(r'^\{([^}]*)\}$');
final RegExp _indexed = RegExp(r'^(\w+)\[(\d+)\]\.(\w+)$');

/// The TEXT a binding resolves to, or null when it addresses nothing —
/// an index past the last cut, a role nobody holds, a token this version
/// does not know. Null prints an empty box, never a literal `{…}`.
///
/// Grammar:
/// `{title}` `{episode}` `{note}`
/// `{cut[i].name|seconds|frames|length}`
/// `{cel[i].name|genga|douga|shiage}`
/// `{total.genga|douga|shiage}`
/// `{staff.<label>.name}` — a colour label's [LayerMark.keySlug]
/// `{canvas.width|height}` `{camera.width|height}`
String? resolveEnvelopeText(String binding, CutEnvelopeSource source) {
  final match = _token.firstMatch(binding.trim());
  if (match == null) {
    return null;
  }
  final path = match.group(1)!;

  final indexed = _indexed.firstMatch(path);
  if (indexed != null) {
    final collection = indexed.group(1)!;
    final index = int.parse(indexed.group(2)!);
    final field = indexed.group(3)!;
    switch (collection) {
      case 'cut':
        if (index >= source.cuts.length) {
          return null;
        }
        final cut = source.cuts[index];
        return switch (field) {
          'name' => cut.name,
          'seconds' => '${cut.seconds}',
          'frames' => '${cut.frames}',
          'length' => cut.lengthLabel,
          _ => null,
        };
      case 'cel':
        if (index >= source.cels.length) {
          return null;
        }
        final cel = source.cels[index];
        return switch (field) {
          'name' => cel.nameInColumn,
          'genga' => cel.countText(cel.genga),
          'douga' => cel.countText(cel.douga),
          'shiage' => cel.countText(cel.shiage),
          _ => null,
        };
      default:
        return null;
    }
  }

  final parts = path.split('.');
  if (parts.length == 1) {
    return switch (parts.first) {
      'title' => source.title,
      'episode' => source.episode,
      'note' => source.note,
      _ => null,
    };
  }
  if (parts.length == 2) {
    return switch (parts) {
      ['total', 'genga'] => source.total.genga?.toString(),
      ['total', 'douga'] => source.total.douga?.toString(),
      ['total', 'shiage'] => source.total.shiage?.toString(),
      ['canvas', 'width'] => _size(source.canvasWidth),
      ['canvas', 'height'] => _size(source.canvasHeight),
      ['camera', 'width'] => _size(source.cameraWidth),
      ['camera', 'height'] => _size(source.cameraHeight),
      _ => null,
    };
  }
  if (_staffSlugIn(parts) case final slug?) {
    final name = source.staff[slug] ?? '';
    return name.isEmpty ? null : name;
  }
  return null;
}

/// What an envelope box prints that someone TYPED — and so what a name
/// typed into the box becomes: the work's episode or title, a CUT line's
/// cut name, a stage's worker on the cut.
///
/// 🗣️I-127-Q1 (유저 2026-10-25) opened the staff boxes; I-127-Q2 (유저
/// 2026-10-27): 「같은 값을 찍는 칸은 전부 — 타임시트 머리와 같은 길」 —
/// the boxes that print what the timesheet's header prints. A box that
/// prints what is COUNTED or measured (a length, a cel count, a size)
/// holds nothing typed, and neither does a cel's letter — its layer's
/// name, which no header prints — nor the logo.
sealed class EnvelopeTypedValue {
  const EnvelopeTypedValue();
}

/// The work's episode — `{episode}`.
final class EnvelopeTypedEpisode extends EnvelopeTypedValue {
  const EnvelopeTypedEpisode();
}

/// The work's title — `{title}`.
final class EnvelopeTypedTitle extends EnvelopeTypedValue {
  const EnvelopeTypedTitle();
}

/// [cut]'s name — `{cut[i].name}`, each CUT line its own cut.
final class EnvelopeTypedCutName extends EnvelopeTypedValue {
  const EnvelopeTypedCutName(this.cut);

  final CutId cut;
}

/// [stage]'s worker on the envelope's cut — `{staff.<label>.name}`.
final class EnvelopeTypedStaffName extends EnvelopeTypedValue {
  const EnvelopeTypedStaffName(this.stage);

  final LayerMark stage;
}

/// What [binding]'s box prints that someone typed, on [source] — or null
/// for a box that prints nothing typed, a CUT line past the last cut, and
/// a label no stage has.
EnvelopeTypedValue? envelopeTypedValueOf(
  String binding,
  CutEnvelopeSource source,
) {
  final path = _token.firstMatch(binding.trim())?.group(1);
  if (path == null) {
    return null;
  }
  if (_indexed.firstMatch(path) case final indexed?) {
    final line = int.parse(indexed.group(2)!);
    return indexed.group(1) == 'cut' &&
            indexed.group(3) == 'name' &&
            line < source.cuts.length
        ? EnvelopeTypedCutName(source.cuts[line].cut)
        : null;
  }
  if (_staffSlugIn(path.split('.')) case final slug?) {
    final stage = everyLayerMark()
        .where((mark) => mark.keySlug == slug)
        .firstOrNull;
    return stage == null ? null : EnvelopeTypedStaffName(stage);
  }
  return switch (path) {
    'episode' => const EnvelopeTypedEpisode(),
    'title' => const EnvelopeTypedTitle(),
    _ => null,
  };
}

/// The label a binding's [parts] name the worker of, or null.
String? _staffSlugIn(List<String> parts) =>
    parts.length == 3 && parts.first == 'staff' && parts.last == 'name'
    ? parts[1]
    : null;

/// The media asset PATH an image binding resolves to: `{logo}`. Null
/// leaves the box empty.
///
/// ⛔There is no `{staff.<role>.stamp}`: a 도장 is made per cut on the
/// envelope itself, not carried by the work's staff (유저 09-25).
String? resolveEnvelopeImage(String binding, CutEnvelopeSource source) {
  final match = _token.firstMatch(binding.trim());
  if (match == null) {
    return null;
  }
  return match.group(1) == 'logo' ? source.logoAssetPath : null;
}

/// A zero size means "not measured yet" and prints nothing rather than 0.
String? _size(int value) => value <= 0 ? null : '$value';
