import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../input/control_press_claim.dart' show ControlPressClaim, silentPress;
import '../theme/app_theme.dart';
import '../theme/disabled_ink.dart';
import '../timeline/memo_token.dart' show ByList, KeptPiece;
import '../widgets/app_tooltip.dart';
import 'editor_action_icons.dart' show actionIconSpan;
import 'editor_action_registry.dart';
import 'editor_shortcut_bindings.dart';
import 'editor_shortcut_scope.dart' show actionLabelOf;
import 'keyboard_board.dart';
import 'shortcut_shelf.dart';

/// The colours of a place's keys: [fill] a key its action stands in, [ink]
/// its letters, [dot] the place's mark beside its name in the list.
///
/// 🗣️the-shortcut-window-reads-like-the-pros-Q4 a (유저 2026-12-13, 「단축키는
/// A대로하자. 이쁘고 좋네」): the drawing approved is the spec — 파랑 캔버스 ·
/// 주황 타임라인 · 콘티 · 보라 맨 위 띠, the key coloured by where its
/// action's button stands.
typedef PlaceColours = ({Color fill, Color ink, Color dot});

const Map<ShortcutShelf, PlaceColours> _placeColours = {
  ShortcutShelf.canvas: (
    fill: Color(0xFF285484),
    ink: Color(0xFFE8EAEC),
    dot: Color(0xFF4A86C8),
  ),
  ShortcutShelf.timeline: (
    fill: Color(0xFFB5793A),
    ink: Color(0xFF141517),
    dot: Color(0xFFD8964F),
  ),
  ShortcutShelf.topStrip: (
    fill: Color(0xFF73609E),
    ink: Color(0xFFF2F0F7),
    dot: Color(0xFF9C88C8),
  ),
};

/// [shelf]'s place's colours.
PlaceColours placeColoursOf(ShortcutShelf shelf) =>
    _placeColours[shelf.path.first]!;

/// What each press of a board presses, as the bindings stand.
///
/// 🚨THE APP'S OWN ANSWER, NOT A COPY OF IT (관제 2026-12-13, card
/// on-windows-a-jis-symbol-key-is-named-by-its-us-twin: 「그림은 법의 함수를
/// 불러 칠하게」): a cap is coloured by the actions whose pressed forms
/// ([EditorShortcutBindings.pressedForms]) accept the key-down the platform
/// sends for it ([KeyCap.downWith]) — the forms the app's shortcuts are
/// built from. What a layout sends is the drawing's to say (measured); what
/// it presses is the law's, and changes with it. A modifier pressed alone
/// is its key as recorded ([EditorShortcutBindings.holds]): its forms
/// answer the letting go, which a drawing has none of.
///
/// The forms are [board]'s — the board drawn (관제 2026-12-13: 「그림은
/// 고른 배열로 법에 묻기」); the app's own are the machine's.
final class BoardReading {
  BoardReading(this._bindings, this._platform, KeyboardBoard board)
    : _forms = _bindings.pressedForms(board: board, platform: _platform),
      _clashes = _bindings.keyClashes;

  final EditorShortcutBindings _bindings;
  final TargetPlatform _platform;
  final Map<String, List<ShortcutActivator>> _forms;
  final List<KeyClash> _clashes;
  final Map<KeyPress, List<EditorActionDefinition>> _at = {};

  /// The actions [press] presses, in the registry's order.
  List<EditorActionDefinition> at(KeyPress press) =>
      _at.putIfAbsent(press, () => _pressedAt(press));

  List<EditorActionDefinition> _pressedAt(KeyPress press) {
    final (cap, held) = press;
    if (cap.pressedWith(held, _platform) case final alone?
        when cap.modifier != null) {
      return [
        for (final definition in _bindings.definitions)
          if (_bindings.holds(definition.id, alone)) definition,
      ];
    }
    final down = cap.downWith(held, _platform);
    if (down == null) {
      return const [];
    }
    final keyboard = PictureKeyboard(held);
    return [
      for (final definition in _bindings.definitions)
        if (_forms[definition.id]!.any(
          (form) => form.accepts(down, keyboard),
        ))
          definition,
    ];
  }

  /// Whether two actions [press] presses clash — hold one key between them
  /// ([EditorShortcutBindings.keyClashes]).
  bool clashesAt(KeyPress press) {
    final there = {for (final definition in at(press)) definition.id};
    return _clashes.any(
      (clash) => clash.holders.where(there.contains).length > 1,
    );
  }
}

/// What a cap shows.
typedef CapLook = ({
  /// The actions it presses with what is held.
  List<EditorActionDefinition> holders,

  /// Two of them clash on it.
  bool clash,

  /// The list is searched by it.
  bool sought,

  /// A modifier, held in the drawing.
  bool held,

  /// The app is handed it — a cap it is not stands dimmed and takes
  /// nothing.
  bool reaches,
});

/// THE KEYBOARD DRAWING — the shortcut window's top (🗣️the-shortcut-window-
/// reads-like-the-pros-Q2 a, 유저 2026-12-13: 「키보드 그림을 목록 위에 늘
/// 둔다」): every key of [board], coloured by the place its action stands
/// in ([placeColoursOf]), red-edged where two clash, ringed where the list
/// is searched by it. A key pressed searches the list by it — a modifier is
/// held, or let go — and an action dropped on it takes it.
class ShortcutKeyboard extends StatelessWidget {
  const ShortcutKeyboard({
    super.key,
    required this.board,
    required this.lookOf,
    required this.onPress,
    required this.onDrop,
  });

  final KeyboardBoard board;
  final CapLook Function(KeyCap cap) lookOf;
  final ValueChanged<KeyCap> onPress;

  /// The action [actionId] dropped on a cap.
  final void Function(KeyCap cap, String actionId) onDrop;

  /// A key's width, a key's height and the gap between two, at full size.
  static const double _unit = 33;
  static const double _keyHeight = 24;
  static const double _gap = 3;

  /// The drawing's size at full size: the function row stands a little
  /// apart from the five under it.
  static const double _rowStep = _keyHeight + _gap;
  static const double _functionRowGap = 6;
  static const Size fullSize = Size(
    boardWidthInKeys * _unit - _gap,
    5 * _rowStep + _functionRowGap + _keyHeight,
  );

  static double _top(int row) =>
      row == 0 ? 0 : row * _rowStep + _functionRowGap;

  /// The drawing's height in [width]: full size, or shrunk with it to fit.
  static double heightIn(double width) =>
      fullSize.height * math.min(1, width / fullSize.width);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) => SizedBox(
      width: room.maxWidth,
      height: heightIn(room.maxWidth),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topCenter,
        child: SizedBox.fromSize(
          size: fullSize,
          child: Stack(
            key: ValueKey<String>('shortcut-board-${board.name}'),
            children: [for (final cap in board.caps) _place(cap)],
          ),
        ),
      ),
    ),
  );

  Widget _place(KeyCap cap) {
    final height = cap.tall ? 2 * _keyHeight + _gap : _keyHeight;
    return Positioned(
      left: cap.x * _unit,
      top: _top(cap.row),
      width: cap.width * _unit - _gap,
      height: height,
      child: _Cap(
        cap: cap,
        look: lookOf(cap),
        onPress: () => onPress(cap),
        onDrop: (actionId) => onDrop(cap, actionId),
      ),
    );
  }
}

/// One key of the drawing, built again only where what it shows changed
/// ([KeptPiece]).
///
/// 🚨F-722 (유저 2026-12-18): 「쉬프트누른채로 키보드 그림 위에 호버하니 렉이
/// 엄청심함」 — Shift down built every cap again, those it changes nothing
/// on among them. ↩️A plain widget: the drawing built is every cap built.
class _Cap extends KeptPiece {
  const _Cap({
    required this.cap,
    required this.look,
    required this.onPress,
    required this.onDrop,
  });

  final KeyCap cap;
  final CapLook look;
  final VoidCallback onPress;
  final ValueChanged<String> onDrop;

  @override
  Object? get facts => (
    cap,
    ByList(look.holders),
    look.clash,
    look.sought,
    look.held,
    look.reaches,
    // ⛔No onPress · onDrop: there is always one of each, and what each
    // closes over is the window's own (R13-2).
  );

  @override
  Widget buildKept(BuildContext context) {
    final names = [for (final holder in look.holders) actionLabelOf(holder)];
    final face = DragTarget<String>(
      onWillAcceptWithDetails: (_) => look.reaches,
      onAcceptWithDetails: (details) => onDrop(details.data),
      builder: (context, candidates, _) =>
          _face(context, dropping: candidates.isNotEmpty),
    );
    final pressable = look.reaches
        ? ControlPressClaim(
            onPressed: onPress,
            child: InkWell(
              mouseCursor: AppCursors.press,
              onTap: silentPress(onPress),
              child: face,
            ),
          )
        : face;
    // 🗣️the-shortcut-window-shows-each-actions-icon (유저 2026-12-14):
    // 「키보드 호버하면 툴팁뜨는것에 아이콘+이름」 — each holder its icon
    // before its name, a line each.
    final shown = TextSpan(
      children: [
        for (final (i, holder) in look.holders.indexed) ...[
          if (i > 0) const TextSpan(text: '\n'),
          actionIconSpan(holder),
          TextSpan(text: names[i]),
        ],
      ],
    );
    return KeyedSubtree(
      key: ValueKey<String>('shortcut-keycap-${cap.id}'),
      child: names.isEmpty
          ? pressable
          : AppTooltip(
              message: names.join('\n'),
              richMessage: shown,
              child: pressable,
            ),
    );
  }

  Widget _face(BuildContext context, {required bool dropping}) {
    final paint = _paintOf(look, dropping: dropping);
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: SuperellipseFace(
            color: paint.fill,
            edge: AppShapes.container(AppShapes.wellRadius, side: paint.edge),
          ),
          child: Center(child: _label(context, paint)),
        ),
        // The ring of the key the list is searched by: its place always
        // laid, drawn while it is sought.
        Positioned.fill(
          left: -2,
          top: -2,
          right: -2,
          bottom: -2,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: AppShapes.container(
                  AppShapes.wellRadius + 2,
                  side: BorderSide(
                    color: look.sought ? AppColors.accent : Colors.transparent,
                    width: 2,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _label(BuildContext context, _CapPaint paint) => Text(
    cap.label,
    maxLines: 1,
    overflow: TextOverflow.clip,
    softWrap: false,
    style: Theme.of(context).textTheme.labelSmall?.copyWith(
      color: paint.ink,
      fontSize: cap.label.length > cap.width * 3 ? 9 : 11,
      height: 1,
      fontWeight: paint.strong ? FontWeight.w700 : FontWeight.w400,
    ),
  );
}

/// The colours a cap is drawn in, and whether its label stands bold.
typedef _CapPaint = ({Color fill, Color ink, BorderSide edge, bool strong});

/// [look]'s colours: the accent while it is held or a row hangs over it,
/// else the place of what it presses (Q4 a), else the well's — each dimmed
/// where the key does not reach the app (🗣️Q5 a: 「지정 못 하는 키는
/// 흐리게」 — the colours, and no layer: `disabled_ink.dart`).
_CapPaint _paintOf(CapLook look, {required bool dropping}) {
  final place = look.holders.isEmpty
      ? null
      : placeColoursOf(look.holders.first.shelf);
  final (fill, ink) = look.held || dropping
      ? (AppColors.accent, AppColors.onAccent)
      : place != null
      ? (place.fill, place.ink)
      : (AppColors.surfaceHigh, AppColors.textDim);
  Color dim(Color color) => dimmedIfDisabled(color, enabled: look.reaches);
  return (
    fill: dim(fill),
    ink: dim(ink),
    edge: look.clash
        ? BorderSide(color: dim(AppColors.danger), width: 2)
        : BorderSide(color: dim(AppColors.hairlineStrong)),
    strong: look.held || place != null,
  );
}
