import 'color_strip.dart';
import 'mesh_shape.dart';
import 'drawn_value.dart';
import 'mask_outline.dart' show MaskPath;
import 'property_track.dart' show KeyExit, KeyValueSpace;
import 'tone_curve.dart';
import 'transform_track.dart'
    show argbKeySpace, doubleKeySpace, menuKeySpace;

/// A place on a paper of whatever size: shares of its width and its height.
typedef PaperShare = ({double x, double y});

/// Where a row stands at rest, and a point whose spec says no other place
/// ([EffectParameterSpec.restsAt]).
const PaperShare paperMiddle = (x: 0.5, y: 0.5);

/// How a parameter's value reads in the lane's value column.
enum EffectParameterUnit {
  /// A bare number (Brightness, Contrast, Saturation, Lightness — the
  /// −100…100 sliders every paint tool shows unitless).
  number,

  /// Degrees (Hue).
  degrees,

  /// Canvas pixels (Blur radii). ★ Canvas pixels, NOT device pixels: the
  /// playback cache renders at a reduced raster and must scale these, or a
  /// half-size preview would show a double-strength blur.
  pixels,

  /// One of the parameter's [EffectParameterSpec.choices] — the value is
  /// the number of the word, the lane a menu, its keys steps
  /// ([menuKeySpace]). 🗣️I-132-Q6 (유저 2026-10-27): 「레인 하나 — 값이
  /// 메뉴, 키프레임은 계단」 — AE's pop-up properties, a colour key's Key
  /// Operation the first.
  choice,

  /// An ARGB colour — keyed as an SE name tag's inks are, in their key space
  /// ([argbKeySpace]) and their type: its keys are [LayerEffect.colors]',
  /// not numbers in [LayerEffect.parameters], so a paste pairs them with a
  /// colour's alone (`laneKeysSpliced` asks the keys' type). The lane is
  /// the shared colour swatch, and unkeyed the spec's default — a colour
  /// has no static value, as the ink never had.
  ///
  /// 🗣️I-132-Q10 (유저 2026-10-27): 「합친다 — 키 색상 = 색 레인 하나(셀
  /// 번호 · 이름표 잉크와 같은 컬러 팝오버)」 · 「ae 기준으로 맞춤」 — and
  /// F-477 (10-26) before it, for the cel number's: 「쓸데없이 빨강파랑초록
  /// 나누지말고」.
  color,

  /// On or off — AE's checkbox, whose value is 1 or 0 to a script (Adobe's
  /// community, read 2026-10-28) as a menu's is the number of its word. So
  /// it is a number here too: its keys step ([menuKeySpace]) and pair with
  /// a number's when pasted, as a menu's do. The lane is a flag's ring —
  /// the value cell IS the control, a tap flips it (F-22).
  flag,

  /// A point on the row's paper — keyed as a transform's Position is, in
  /// its lane's own words: its keys are [LayerEffect.points]', a track
  /// whose Position alone is keyed, so it keys, walks a path, takes a
  /// value, resets and names as Position does, and the canvas places it
  /// with a cross. Unkeyed it rests where a row does: the paper's middle.
  ///
  /// 🗣️I-132-Q12 b (유저 2026-10-28): 「효과 매개변수에 「점」 종류를 새로」 —
  /// a point of each effect's own (a radial blur's centre, a lens flare's
  /// later), where a cel number's stand is the picture it draws.
  point,

  /// Another row of the effect's cut, or none — no number and NO KEYS: its
  /// row is [LayerEffect.layers]', the one value at every frame. The lane
  /// is a menu, as a [choice]'s, of none and the cut's rows by name.
  ///
  /// 🗣️I-132-Q16 a (유저 2026-10-28): 「「레이어」는 같은 컷의 행을 고르는
  /// 메뉴(없음 + 행 이름들, 키 없음)」 — a camera lens blur's blur map the
  /// first. A row that is not the cut's — deleted, or an effect pasted
  /// into another cut — reads as none, as a dangling attach does
  /// (`attachedBaseOf`).
  layer,

  /// Hertz — a sound filter's corner (an equalizer's cuts).
  ///
  /// 🗣️audio-fx-grows-like-the-pros Q2 (유저 2026-11-17): 「시안 3 · 시안 1
  /// + 성격 프리셋」 — the drawn lanes are ローカット (Hz) · ハイカット (Hz).
  hertz,

  /// Decibels — a sound filter's gain (an equalizer's shelves), the lanes
  /// 低域 (dB) · 高域 (dB) of the same design.
  decibels,

  /// Milliseconds — a sound filter's time (a compressor's attack and
  /// release; audio-fx-second-effect-and-presets ①).
  milliseconds,

  /// How many to one — a compressor's ratio, the decibels over its
  /// threshold that go in for each that comes out.
  ratio,

  /// A mask's corners ([MaskPath]) — AE's Mask Path: its keys are
  /// [LayerEffect.handDrawn]'s, walked corner by corner, and the canvas's
  /// handles are what edits them. The lane says how many corners there are.
  ///
  /// 🗣️fx-masks-and-mattes-Q4 (유저 2026-12-19, 「그림대로 만든다」): 「폴리곤 ·
  /// 올가미의 「パス」 레인(꼭짓점 목록 키 보간) + 캔버스에서 꼭짓점 점 끌기」.
  path,

  /// A curve from what is put in to what comes out ([ToneCurve]), its keys
  /// [LayerEffect.handDrawn]'s: the lane's value cell shows it and opens
  /// the graph it is drawn in, the pen's own.
  curve,

  /// A strip of colours ([ColorStrip]), its keys [LayerEffect.handDrawn]'s:
  /// the lane's value cell shows it and opens the window its stops are laid
  /// in.
  strip,

  /// How a mesh laid over the picture carries it ([MeshShape]), its keys
  /// [LayerEffect.handDrawn]'s: the canvas is where its handles are carried.
  mesh,

  /// A command — no value and no keys: the lane's value cell is a button
  /// that does it.
  ///
  /// 🗣️fx-masks-and-mattes (유저 2026-12-17): 「왜 작성버튼으로 작성하게
  /// 하냐면, 새 도구를 만들고싶지 않아서」 — a mask's Draw the first.
  command,
}

/// One word of a menu parameter ([EffectParameterUnit.choice]).
class EffectChoice {
  const EffectChoice({
    required this.id,
    required this.label,
    this.ownWords = false,
  });

  /// What the word's strings are keyed by (`effectChoice.<id>`).
  final String id;

  /// The English word, the one a table without it reads.
  final String label;

  /// Whether [label] is its maker's own word, which no table translates —
  /// a plugin's (`FxPluginDescription`): its ids are the plugin's to pick,
  /// and one that is also an id of the app's would read the app's word.
  final bool ownWords;
}

/// One parameter of one effect kind: its id, label, default and range.
/// The specs ARE the schema — the lane UI, the value parser, the JSON
/// round-trip and the resolver all read this table instead of repeating a
/// switch per effect.
class EffectParameterSpec {
  const EffectParameterSpec({
    required this.id,
    required this.label,
    required this.defaultValue,
    required this.minimum,
    required double maximum,
    this.unit = EffectParameterUnit.number,
    this.holds = false,
    this.ownWords = false,
  }) : assert(
         unit != EffectParameterUnit.choice &&
             unit != EffectParameterUnit.color &&
             unit != EffectParameterUnit.flag &&
             unit != EffectParameterUnit.point &&
             unit != EffectParameterUnit.layer &&
             unit != EffectParameterUnit.path &&
             unit != EffectParameterUnit.curve &&
             unit != EffectParameterUnit.strip &&
             unit != EffectParameterUnit.mesh &&
             unit != EffectParameterUnit.command,
         'A menu is EffectParameterSpec.choice, a colour '
         'EffectParameterSpec.color, a flag EffectParameterSpec.flag, a '
         'point EffectParameterSpec.point, a row EffectParameterSpec.layer, '
         'a path EffectParameterSpec.path, a curve EffectParameterSpec.curve, '
         'a strip EffectParameterSpec.strip, a mesh '
         'EffectParameterSpec.mesh and a command '
         'EffectParameterSpec.command — none has a range of its own.',
       ),
       _maximum = maximum,
       restsAt = paperMiddle,
       restsDrawn = null,
       choices = const [];

  /// So much more or less, a hundredth each: −100…100, neither at 0.
  const EffectParameterSpec.signedPercent({
    required this.id,
    required this.label,
  }) : defaultValue = 0,
       minimum = -100,
       _maximum = 100,
       unit = EffectParameterUnit.number,
       holds = false,
       ownWords = false,
       restsAt = paperMiddle,
       restsDrawn = null,
       choices = const [];

  /// A menu of [choices], the word [defaultValue] counts to — the first
  /// unless it says — chosen until a key or a value says otherwise.
  const EffectParameterSpec.choice({
    required this.id,
    required this.label,
    required this.choices,
    int defaultValue = 0,
    this.ownWords = false,
  }) : defaultValue = defaultValue + 0.0,
       minimum = 0,
       _maximum = null,
       restsAt = paperMiddle,
       restsDrawn = null,
       holds = true,
       unit = EffectParameterUnit.choice;

  /// A colour ([EffectParameterUnit.color]), [defaultValue] until a key or a
  /// value says otherwise — any ARGB there is.
  const EffectParameterSpec.color({
    required this.id,
    required this.label,
    required int defaultValue,
    this.ownWords = false,
  }) : defaultValue = defaultValue + 0.0,
       minimum = 0,
       _maximum = 0xFFFFFFFF + 0.0,
       restsAt = paperMiddle,
       restsDrawn = null,
       holds = false,
       unit = EffectParameterUnit.color,
       choices = const [];

  /// A flag ([EffectParameterUnit.flag]), off until a key or a value says
  /// otherwise — or on, where After Effects' checkbox of the name starts
  /// on, or a plugin's (`FxPluginDescription`): its default is the plugin's
  /// to say.
  const EffectParameterSpec.flag({
    required this.id,
    required this.label,
    bool on = false,
    this.ownWords = false,
  }) : defaultValue = on ? 1 : 0,
       minimum = 0,
       _maximum = 1,
       restsAt = paperMiddle,
       restsDrawn = null,
       holds = true,
       unit = EffectParameterUnit.flag,
       choices = const [];

  /// A point ([EffectParameterUnit.point]): no number at all — its keys
  /// are [LayerEffect.points]', and unkeyed it stands where [restsAt] says.
  const EffectParameterSpec.point({
    required this.id,
    required this.label,
    this.restsAt = paperMiddle,
    this.ownWords = false,
  }) : defaultValue = 0,
       minimum = 0,
       _maximum = 0,
       restsDrawn = null,
       holds = false,
       unit = EffectParameterUnit.point,
       choices = const [];

  /// A row of the effect's cut ([EffectParameterUnit.layer]): no number and
  /// no keys — its row is [LayerEffect.layers]', none until one is picked.
  const EffectParameterSpec.layer({
    required this.id,
    required this.label,
    this.ownWords = false,
  }) : defaultValue = 0,
       minimum = 0,
       _maximum = 0,
       restsAt = paperMiddle,
       restsDrawn = null,
       holds = false,
       unit = EffectParameterUnit.layer,
       choices = const [];

  /// A mask's corners ([EffectParameterUnit.path]): no number at all — its
  /// keys are [LayerEffect.handDrawn]'s, and unkeyed there are none.
  const EffectParameterSpec.path({required String id, required String label})
    : this._drawn(id, label, EffectParameterUnit.path, MaskPath.none);

  /// A curve ([EffectParameterUnit.curve]): straight until a key says
  /// otherwise.
  const EffectParameterSpec.curve({required String id, required String label})
    : this._drawn(id, label, EffectParameterUnit.curve, ToneCurve.straight);

  /// A strip of colours ([EffectParameterUnit.strip]): [defaultStrip] until
  /// a key says otherwise.
  const EffectParameterSpec.strip({
    required String id,
    required String label,
    required ColorStrip defaultStrip,
  }) : this._drawn(id, label, EffectParameterUnit.strip, defaultStrip);

  /// A mesh ([EffectParameterUnit.mesh]): the picture as it is until a key
  /// says otherwise.
  const EffectParameterSpec.mesh({required String id, required String label})
    : this._drawn(id, label, EffectParameterUnit.mesh, MeshShape.atRest);

  const EffectParameterSpec._drawn(
    this.id,
    this.label,
    this.unit,
    this.restsDrawn,
  ) : defaultValue = 0,
      minimum = 0,
      _maximum = 0,
      restsAt = paperMiddle,
      holds = false,
      choices = const [],
      ownWords = false;

  /// A command ([EffectParameterUnit.command]): nothing is held for it.
  const EffectParameterSpec.command({required this.id, required this.label})
    : defaultValue = 0,
      minimum = 0,
      _maximum = 0,
      restsAt = paperMiddle,
      restsDrawn = null,
      holds = false,
      unit = EffectParameterUnit.command,
      choices = const [],
      ownWords = false;

  final String id;
  final String label;
  final double defaultValue;
  final double minimum;
  final double? _maximum;
  final EffectParameterUnit unit;

  /// Where a point stands while no key puts it anywhere.
  ///
  /// 🗣️08-07: 「위치는 기본값으로 — 기본 트랜스폼 fx 의 위치 기준, 늘 하던 대로
  /// 공통된 거 사용」 — the paper's middle, but where the two of one effect
  /// would lie on each other there: a gradient's begin at After Effects' own.
  final PaperShare restsAt;

  /// What is drawn while no key says otherwise — null for all that is not
  /// drawn by hand ([DrawnValue]).
  final DrawnValue? restsDrawn;

  /// The drawn value [json] tells, of this parameter's kind
  /// ([DrawnValue.toJson]).
  DrawnValue drawnOf(Object? json) => switch (unit) {
    EffectParameterUnit.path => MaskPath.fromJson(json),
    EffectParameterUnit.curve => ToneCurve.fromJson(json),
    EffectParameterUnit.strip => ColorStrip.fromJson(json),
    EffectParameterUnit.mesh => MeshShape.fromJson(json),
    _ => throw ArgumentError.value(unit, id, 'nothing is drawn for it'),
  };

  /// Whether it is drawn on the canvas and nowhere else — a mask's corners,
  /// a mesh's handles: its lane says how much of it there is, and no more.
  bool get isDrawnOnTheCanvas =>
      unit == EffectParameterUnit.path || unit == EffectParameterUnit.mesh;

  /// Whether [label] is its maker's own word, which no table translates
  /// ([EffectChoice.ownWords]) — a plugin's parameter.
  final bool ownWords;

  /// The words a menu parameter holds one of; empty for a number.
  final List<EffectChoice> choices;

  /// The largest value — a menu's last word.
  double get maximum => _maximum ?? (choices.length - 1).toDouble();

  /// Whether the value stands from a key to the next: nothing lies between
  /// two of a menu's words, nor between on and off — nor between two speeds
  /// an effect runs on by ([EffectKind.running]).
  final bool holds;

  /// Whether it holds a number, its keys a number's
  /// ([LayerEffect.parameters]) — every unit but the ones whose value is
  /// kept as what it is: a colour, a point, a row, what is drawn by hand —
  /// and a command, which has none.
  bool get isANumber => switch (unit) {
    EffectParameterUnit.color ||
    EffectParameterUnit.point ||
    EffectParameterUnit.layer ||
    EffectParameterUnit.path ||
    EffectParameterUnit.curve ||
    EffectParameterUnit.strip ||
    EffectParameterUnit.mesh ||
    EffectParameterUnit.command => false,
    EffectParameterUnit.number ||
    EffectParameterUnit.degrees ||
    EffectParameterUnit.pixels ||
    EffectParameterUnit.choice ||
    EffectParameterUnit.flag ||
    EffectParameterUnit.hertz ||
    EffectParameterUnit.decibels ||
    EffectParameterUnit.milliseconds ||
    EffectParameterUnit.ratio => true,
  };

  /// How the value walks between two keys: a menu and a flag step, a number
  /// lerps. A colour's keys are not numbers, and walk in [argbKeySpace].
  KeyValueSpace<double> get keySpace {
    assert(
      isANumber,
      'A colour keys in argbKeySpace, over LayerEffect.colors, a point as a '
      'Position does, over LayerEffect.points, what is drawn by hand in '
      'drawnValueKeySpace, over LayerEffect.handDrawn, and a row and a '
      'command not at all.',
    );
    return holds ? menuKeySpace : doubleKeySpace;
  }

  /// How a key made on this lane leaves — a step's holds, so its mark says
  /// the step [keySpace] takes; null where a key leaves as it always has.
  KeyExit? get keyExit => holds ? KeyExit.hold : null;

  double clamp(double value) => value.clamp(minimum, maximum).toDouble();
}

/// Whether a flag's [value] is on ([EffectParameterUnit.flag]): the nearer
/// of 0 and 1, as a menu reads the nearer of its words — a number pasted on
/// is either.
bool effectFlagIsOn(double value) => value >= 0.5;
