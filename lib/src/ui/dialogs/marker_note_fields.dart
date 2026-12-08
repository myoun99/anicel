import 'package:flutter/material.dart';

import '../../models/block_marker.dart';
import '../../models/ruler_marker.dart' show RulerMarkerColor;
import '../text/app_strings.dart';
import '../text/typed_text.dart';
import '../theme/ruler_marker_palette.dart';
import '../widgets/app_window.dart';
import '../widgets/pill_strip.dart';

/// A marker's note as a window takes it: its words on one line and its
/// colour among the six — a ruler marker's window (I-169) and a block
/// marker's place in the name window (I-186) both.
///
/// 🗣️I-186 (유저 2026-12-01): 「마커 색은 룰러 마커랑 법 통일. 관련된거
/// 최대한 통일」.
///
/// Keys: `<keyPrefix>-text-field` and `<keyPrefix>-color-<name>`.
class MarkerNoteFields extends StatelessWidget {
  const MarkerNoteFields({
    super.key,
    required this.keyPrefix,
    required this.textLabel,
    required this.textController,
    required this.color,
    required this.onColor,
    this.leads = false,
    this.onSubmitted,
  });

  final String keyPrefix;

  /// The cap over the words.
  final String textLabel;

  final TextEditingController textController;

  /// The colour picked, lit among the six.
  final RulerMarkerColor color;

  final ValueChanged<RulerMarkerColor> onColor;

  /// Whether the words are what the window is about — the field takes the
  /// focus and its cap the accent (a ruler marker's window) — rather than
  /// standing under another field (the name window's).
  final bool leads;

  /// What Enter in the words does — the window's primary button, as in an
  /// SE block's (F-584); null where it does nothing.
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppWindowField(
          label: textLabel,
          emphasized: leads,
          child: TextField(
            key: ValueKey<String>('$keyPrefix-text-field'),
            controller: textController,
            autofocus: leads,
            onSubmitted: onSubmitted,
            inputFormatters: typedText(),
          ),
        ),
        const SizedBox(height: 12),
        // 🗣️I-169-Q4 (유저 2026-11-13): 「여러 색」 — one of six, always: a
        // grouped choice wears the pills (유저 2026-09-09), each with its
        // ribbon's colour before its name.
        AppWindowField(
          label: strings.rulerMarkerColorLabel,
          child: PillStrip(
            items: [
              for (final each in RulerMarkerColor.values)
                PillItem(
                  keyValue: '$keyPrefix-color-${each.name}',
                  label: markerColorName(strings, each),
                  selected: color == each,
                  onTap: () => onColor(each),
                  leading: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: rulerMarkerRibbon(each),
                    ),
                    child: const SizedBox.square(dimension: _swatchSize),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A block marker being edited in a block's window (I-186): its words and
/// its colour as the window holds them, until OK hands back [edited].
///
/// 🗣️유저 2026-12-01: 「마크있는곳에서 편집버튼 누르면(혹은 그 칸을
/// 더블클릭하던) 이름편집에 추가로 마커편집 항목 등장. 색 바꿀수있고 메모
/// 적을수있음」 — so each block window holds one where its cell has a
/// marker, and shows [fields] under its own.
///
/// ⛔It holds no controller: its words' field is its own widget's, gone
/// with the field. ↩️It held the field's controller and the window's
/// caller disposed it when the window's answer came back — while the
/// window was still closing and its field still being built (🔬12-08,
/// `A TextEditingController was used after being disposed` on OK).
class BlockMarkerEdit {
  BlockMarkerEdit(BlockMarker marker)
    : _text = marker.text,
      _color = marker.color;

  String _text;
  RulerMarkerColor _color;

  /// The marker as the window leaves it — the words as typed, a space a
  /// glyph's place as on a ruler marker's ribbon.
  BlockMarker get edited => BlockMarker(text: _text, color: _color);

  /// The marker's place in the window, under the window's own fields —
  /// [setState] being the window's, so a colour picked shows at once.
  Widget fields(StateSetter setState) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: _BlockMarkerFields(edit: this, setState: setState),
  );
}

/// [BlockMarkerEdit]'s fields, with the words' controller they own.
class _BlockMarkerFields extends StatefulWidget {
  const _BlockMarkerFields({required this.edit, required this.setState});

  final BlockMarkerEdit edit;
  final StateSetter setState;

  @override
  State<_BlockMarkerFields> createState() => _BlockMarkerFieldsState();
}

class _BlockMarkerFieldsState extends State<_BlockMarkerFields> {
  late final TextEditingController _text = TextEditingController(
    text: widget.edit._text,
  )
    ..addListener(() => widget.edit._text = _text.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MarkerNoteFields(
    keyPrefix: 'block-marker',
    textLabel: AppText.strings.blockMarkerLabel,
    textController: _text,
    color: widget.edit._color,
    onColor: (color) => widget.setState(() => widget.edit._color = color),
  );
}

/// The dot a colour's pill wears — the label flyout's (14).
const double _swatchSize = 14;

/// What [color] is called wherever a marker's colour is picked — the
/// windows' pills and the marker button's caret.
String markerColorName(AppStrings strings, RulerMarkerColor color) =>
    switch (color) {
      RulerMarkerColor.yellow => strings.rulerMarkerColorYellow,
      RulerMarkerColor.orange => strings.rulerMarkerColorOrange,
      RulerMarkerColor.pink => strings.rulerMarkerColorPink,
      RulerMarkerColor.sky => strings.rulerMarkerColorSky,
      RulerMarkerColor.violet => strings.rulerMarkerColorViolet,
      RulerMarkerColor.white => strings.rulerMarkerColorWhite,
    };
