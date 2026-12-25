import 'package:flutter/material.dart';

import '../../models/canvas_resize_anchor.dart';
import '../../models/canvas_size.dart';
import '../../models/media_asset.dart' show MediaFitMode;
import '../import/fit_flyout_button.dart';
import '../widgets/app_window.dart';
import 'dialog_verb.dart' show submitActions;
import 'size_fields_row.dart';
import '../widgets/typed_numbers.dart';
import '../text/app_strings.dart';
import '../text/full_width_numerals.dart' show halfWidthInt;
import '../input/control_press_claim.dart';
import '../theme/app_theme.dart' show AppCursors, AppShapes;
import 'app_confirm_dialog.dart';

/// What the canvas-size dialog confirms: the new size, the anchor the
/// existing artwork stays pinned to, and how the picture goes onto the new
/// canvas (I-180) — born, the default, moves it by the anchor and changes
/// nothing in it; a fit stands it in the middle, fitted (🗣️I-180-Q5 a).
class CanvasResizeRequest {
  const CanvasResizeRequest({
    required this.size,
    required this.anchor,
    this.fit = MediaFitMode.born,
  });

  final CanvasSize size;
  final CanvasResizeAnchor anchor;
  final MediaFitMode fit;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CanvasResizeRequest &&
          other.size == size &&
          other.anchor == anchor &&
          other.fit == fit;

  @override
  int get hashCode => Object.hash(size, anchor, fit);

  @override
  String toString() =>
      'CanvasResizeRequest(size: $size, anchor: $anchor, fit: $fit)';
}

/// Canvas-size dialog for a cut. Pops a [CanvasResizeRequest], or nothing on
/// cancel. The 9-way anchor grid (center by default, like Photoshop/Clip
/// Studio) chooses where existing artwork stays pinned; cropped strokes are
/// kept and reappear if the canvas grows again.
class CanvasSizeDialog extends StatefulWidget {
  const CanvasSizeDialog({
    super.key,
    required this.initialSize,
    this.onAdjustOnCanvas,
  });

  static const int minDimension = 1;

  /// User decision 2026-08-25 (D4): raised from 8192 to 16384.
  ///
  /// Two different 8192s lived in this app and only one of them was ever a
  /// limit. THIS one validates what may be typed, so it decides how big a
  /// document can be. The other -- `_maxBufferSide` in
  /// canvas_layer_stack_view.dart -- caps the DISPLAY buffer, and crossing
  /// it falls back to a direct walk, which is always correct and only costs
  /// more. The model itself never had a ceiling; the dialog did.
  /// Do not "unify" the two constants: they answer different questions.
  static const int maxDimension = 16384;

  /// The typed dimension in [text], or null when it is not a whole number
  /// inside [minDimension]..[maxDimension].
  ///
  /// Lives here because the bounds do: the camera-size dialog reads the
  /// same two constants, so one parser is the only way the two can answer
  /// "how big may a document dimension be typed" with one voice.
  static int? parseDimension(String text) {
    final value = halfWidthInt(text);
    if (value == null || value < minDimension || value > maxDimension) {
      return null;
    }
    return value;
  }

  /// The size typed into [width] × [height] ([SizeFieldsRow]), or null
  /// while either is not a dimension ([parseDimension]) — what every size
  /// window confirms: this one, the camera's and the new cut's.
  static CanvasSize? enteredSize(
    TextEditingController width,
    TextEditingController height,
  ) {
    final across = parseDimension(width.text);
    final down = parseDimension(height.text);
    if (across == null || down == null) {
      return null;
    }
    return CanvasSize(width: across, height: down);
  }

  final CanvasSize initialSize;

  /// Opens the canvas's adjust ON the canvas, the window closing to show
  /// it (I-79-Q3, 유저 2026-10-08: 「캔버스에서 조정」). Null greys the
  /// button out.
  final VoidCallback? onAdjustOnCanvas;

  @override
  State<CanvasSizeDialog> createState() => _CanvasSizeDialogState();
}

class _CanvasSizeDialogState extends State<CanvasSizeDialog> {
  CanvasResizeAnchor _anchor = CanvasResizeAnchor.center;
  MediaFitMode _fit = MediaFitMode.born;

  @override
  Widget build(BuildContext context) {
    final keys = confirmDialogKeys('canvas-size');
    final strings = AppText.strings;
    return SizeWindow(
      keyPrefix: 'canvas-size',
      windowKey: keys.window,
      actionKeys: (cancel: keys.decline, submit: keys.accept),
      title: strings.canvasSizeTitle,
      titleIcon: Icons.crop_outlined,
      initialSize: widget.initialSize,
      presets: canvasSizePresetGroups,
      onAdjustOnCanvas: widget.onAdjustOnCanvas,
      rest: [const SizedBox(height: 12), ..._placeFields()],
      submitLabel: strings.commonResize,
      onSubmit: (size) => Navigator.of(context).pop(
        CanvasResizeRequest(size: size, anchor: _anchor, fit: _fit),
      ),
    );
  }

  /// How the picture goes onto the new canvas: fitted to it, or kept to an
  /// anchor as it was born.
  List<Widget> _placeFields() => [
    AppWindowField(
      label: AppText.strings.imFit,
      child: FitFlyoutButton(
        keyPrefix: 'canvas-size-fit',
        fit: _fit,
        expand: true,
        onPicked: (fit) => setState(() => _fit = fit),
      ),
    ),
    const SizedBox(height: 12),
    // ⛔No caption beside the grid: the rule against explaining a control
    // under it (no-explanatory-ui-copy). ↩️It said what an anchor is, that
    // cropped strokes come back, and the size range — which the fields
    // already enforce by refusing what is outside it.
    //
    // 🗣️I-180-Q5 a (「늘 가운데(임포트와 같음)」): a fit stands the picture
    // in the middle whatever the anchor says, so the grid keeps its place
    // and goes dark under one — born alone reads it.
    _AnchorGrid(
      selected: _anchor,
      onSelected: _fit == MediaFitMode.born
          ? (anchor) => setState(() => _anchor = anchor)
          : null,
    ),
  ];
}

/// THE WINDOW THAT IS FOR A SIZE: a width and a height ([SizeFieldsRow]),
/// typed into from the keyboard as it stands ([TypedNumbers]), the presets
/// that fill them ([SizePresetsRow]), and [rest] under them.
///
/// 🚨ONE window for the canvas's size and the camera's. ↩️Each spelled it
/// out around the rows the two shared — the fields' text, a preset picked,
/// the submit — till typing into it would have made that a copy more
/// (I-238, 2026-12-23). The new cut's window is not one: it is a name's and
/// a length's too.
class SizeWindow extends StatefulWidget {
  const SizeWindow({
    super.key,
    required this.keyPrefix,
    required this.windowKey,
    required this.actionKeys,
    required this.title,
    required this.titleIcon,
    required this.initialSize,
    required this.presets,
    required this.submitLabel,
    required this.onSubmit,
    this.onAdjustOnCanvas,
    this.rest = const [],
  });

  /// What its fields and its presets are keyed under.
  final String keyPrefix;
  final ValueKey<String> windowKey;
  final ({ValueKey<String> cancel, ValueKey<String> submit}) actionKeys;
  final String title;
  final IconData titleIcon;
  final CanvasSize initialSize;
  final List<List<SizePreset>> presets;
  final String submitLabel;

  /// Handed the size entered; it stands off while there is none
  /// ([CanvasSizeDialog.enteredSize]).
  final ValueChanged<CanvasSize> onSubmit;

  /// [SizePresetsRow.onAdjustOnCanvas].
  final VoidCallback? onAdjustOnCanvas;

  /// What the window asks besides its size.
  final List<Widget> rest;

  @override
  State<SizeWindow> createState() => _SizeWindowState();
}

class _SizeWindowState extends State<SizeWindow> {
  late final TextEditingController _width = TextEditingController(
    text: '${widget.initialSize.width}',
  );
  late final TextEditingController _height = TextEditingController(
    text: '${widget.initialSize.height}',
  );
  final FocusNode _widthKeyboard = FocusNode();
  final FocusNode _heightKeyboard = FocusNode();

  @override
  void dispose() {
    _width.dispose();
    _height.dispose();
    _widthKeyboard.dispose();
    _heightKeyboard.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  void _applyPreset(CanvasSize size) {
    setState(() {
      _width.text = '${size.width}';
      _height.text = '${size.height}';
    });
  }

  List<TypedNumber> _numbers() => [
    for (final (side, controller, keyboard) in [
      ('width', _width, _widthKeyboard),
      ('height', _height, _heightKeyboard),
    ])
      (
        keyValue: '${widget.keyPrefix}-$side-field',
        onTyped: (typed) {
          controller.text = '$typed';
          _changed();
        },
        startsAt: null,
        keyboard: keyboard,
      ),
  ];

  CanvasSize? get _entered => CanvasSizeDialog.enteredSize(_width, _height);

  /// Read as it is asked, not as the window was last built: an Enter can
  /// come in one frame with the last digit.
  void _submit() {
    if (_entered case final size?) {
      widget.onSubmit(size);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entered = _entered;
    return TypedNumbers(
      numbers: _numbers,
      onEnter: _submit,
      child: AppWindow(
        windowKey: widget.windowKey,
        title: widget.title,
        titleIcon: widget.titleIcon,
        onClose: () => Navigator.of(context).pop(),
        // The presets row with 「캔버스에서 조정」 overflowed 380.
        width: 460,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizeFieldsRow(
              keyPrefix: widget.keyPrefix,
              widthController: _width,
              heightController: _height,
              widthKeyboard: _widthKeyboard,
              heightKeyboard: _heightKeyboard,
              onChanged: _changed,
            ),
            const SizedBox(height: 12),
            SizePresetsRow(
              keyPrefix: widget.keyPrefix,
              groups: widget.presets,
              entered: entered,
              onPicked: _applyPreset,
              onAdjustOnCanvas: widget.onAdjustOnCanvas,
            ),
            ...widget.rest,
          ],
        ),
        actions: submitActions(
          context,
          label: widget.submitLabel,
          keys: widget.actionKeys,
          onSubmit: entered == null ? null : _submit,
        ),
      ),
    );
  }
}

/// The Photoshop-style 3×3 anchor picker.
class _AnchorGrid extends StatelessWidget {
  const _AnchorGrid({required this.selected, required this.onSelected});

  static const _rows = <List<CanvasResizeAnchor>>[
    [
      CanvasResizeAnchor.topLeft,
      CanvasResizeAnchor.topCenter,
      CanvasResizeAnchor.topRight,
    ],
    [
      CanvasResizeAnchor.centerLeft,
      CanvasResizeAnchor.center,
      CanvasResizeAnchor.centerRight,
    ],
    [
      CanvasResizeAnchor.bottomLeft,
      CanvasResizeAnchor.bottomCenter,
      CanvasResizeAnchor.bottomRight,
    ],
  ];

  final CanvasResizeAnchor selected;

  /// Null keeps the grid where it is, dark and deaf.
  final ValueChanged<CanvasResizeAnchor>? onSelected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final pick = onSelected;
    final dark = colorScheme.onSurface.withValues(alpha: 0.38);
    final on = pick == null ? dark : colorScheme.primary;
    final off = pick == null ? dark : colorScheme.onSurfaceVariant;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: AppShapes.container(
          AppShapes.wellRadius,
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final row in _rows)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final anchor in row)
                  ControlPressClaim(
                    onPressed: pick == null ? null : () => pick(anchor),
                    child: InkWell(
                      mouseCursor: AppCursors.press,
                      key: ValueKey<String>(
                        'canvas-size-anchor-${anchor.name}',
                      ),
                      onTap: silentPress(
                        pick == null ? null : () => pick(anchor),
                      ),
                      child: SizedBox(
                        width: 26,
                        height: 26,
                        child: Center(
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: anchor == selected
                                  ? on
                                  : Colors.transparent,
                              border: Border.all(
                                color: anchor == selected ? on : off,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
