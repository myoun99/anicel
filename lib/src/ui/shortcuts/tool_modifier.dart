/// WHAT A KEY HELD DURING A TOOL'S DRAG MEANS — one row of the shortcut
/// window each, under 캔버스 › 도구 › 도구 수정자, and every tool that reads
/// the meaning reads the keys that row holds (`ToolModifierHeld`).
///
/// 🗣️F-714-Q1 (유저 2026-12-16): 「일단 그런 도구 수정자도 그냥 단축키에 싹
/// 등록하자. 애초에 단축키가 중복되서 발생한것으로 보이니까」 — and -Q4 a
/// (the same day, 「뜻마다 한 줄」): ONE row per meaning, whichever tools
/// read it. Moving the constraint to Ctrl moves it for every one of them.
/// ↩️Each tool asked Shift, Alt or Ctrl itself, the meanings tabled only on
/// the law card (2026-11-01, modifier-keys-are-not-one-key-yet-Q1).
///
/// ⛔Not here: a slider's fine Shift, a caret's range Shift, the wheel's
/// axis Shift, and the timeline graph's own keys (-Q4's why) — those are no
/// tool's modifier.
enum ToolModifier {
  /// One way · 45° · the ratio kept — a stroke, the sheet's ink, the line
  /// preview, a stamp, the lasso, a shape, a selection moved, an anchor, a
  /// warp point, a guide's point, the row box and the text box. Read while
  /// the drag runs.
  constrain,

  /// An outline traced with the select tool is added to the selection.
  /// Read where the outline begins (I-110-Q1 「누른 시점으로 가른다」).
  addToSelection,

  /// An outline traced with the select tool is taken out of the selection
  /// — with [addToSelection] held as well, the two intersect. Read where
  /// the outline begins and again as the hand comes up (F-714-Q2 a).
  subtractFromSelection,

  /// A transform handle scales about the corner across from it rather
  /// than the box's middle (유저 2026-09-20 「수정자 클튜가 alt니까 alt로가자」).
  /// Read while the handle is dragged.
  farCorner,

  /// A shape is drawn out from where the press began, as its middle
  /// (I-190-Q2). Read while the drag runs.
  fromCentre,

  /// While typing, a press on the text box takes the box rather than the
  /// caret (I-96). Read at the press.
  grabTextBox,
}

/// Whether [a] and [b] are read in one moment of one drag — two rows that
/// CLASH where they hold one key, the drag then answering both at once.
///
/// 🗣️F-714-Q4 (the why the answer was given on): 「같은 때 읽는 두 줄이 같은
/// 키면 충돌」 — and, -Q1 b, a held key pressed BEFORE a press is a hold's
/// and one pressed during it the tool's, so a hold's key is no tool
/// modifier's clash at all. Read from where each tool asks its meaning:
/// - an outline's press asks [addToSelection] and [subtractFromSelection]
///   — the same key would make every add an intersect;
/// - a shape's drag asks [constrain] and [fromCentre] at every move;
/// - an outline's lift asks [subtractFromSelection] as the trace it ends
///   asks [constrain].
/// [addToSelection] and [constrain] share Shift by I-110-Q1's own answer:
/// held at the press it adds, pressed during the trace it locks — two
/// moments, no clash.
bool toolModifiersReadTogether(ToolModifier a, ToolModifier b) =>
    a != b &&
    _readTogether.any((pair) => pair.contains(a) && pair.contains(b));

const _readTogether = [
  {ToolModifier.addToSelection, ToolModifier.subtractFromSelection},
  {ToolModifier.constrain, ToolModifier.fromCentre},
  {ToolModifier.constrain, ToolModifier.subtractFromSelection},
];
