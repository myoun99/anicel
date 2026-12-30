import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/color_strip.dart';
import '../repaint_props.dart';
import '../text/app_strings.dart' show AppText;
import '../theme/app_theme.dart';
import 'anchored_popup.dart';
import 'color_swatch_button.dart';
import 'field_slider.dart';
import 'handle_mark.dart';
import 'owning_axis_grip.dart';
import 'pressure_curve_popup.dart' show ShapeReset;
import 'rail_glyph_button.dart' show RailPlateButton;
import 'setting_source_button.dart' show SettingSourceButton;

/// A strip of colours as a value: it is drawn as it is, and a press opens
/// the window its stops are laid in ([_ColorStripEditor]).
class ColorStripButton extends StatelessWidget {
  const ColorStripButton({
    super.key,
    required this.keyValue,
    required this.title,
    required this.strip,
    required this.rest,
    required this.onChanged,
    required this.onSettled,
    this.enabled = true,
  });

  final String keyValue;

  /// What the window is called: the value's own name.
  final String title;
  final ColorStrip strip;

  /// What its reset puts back.
  final ColorStrip rest;

  /// See [_ColorStripEditor].
  final ValueChanged<ColorStrip> onChanged;
  final VoidCallback onSettled;
  final bool enabled;

  static const double height = 16;

  @override
  Widget build(BuildContext context) => Builder(
    builder: (anchor) => RailPlateButton(
      key: ValueKey<String>(keyValue),
      tooltip: '',
      onPressed: enabled ? () => unawaited(_open(anchor)) : null,
      shape: AppShapes.container(_corner),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: _StripPainter(strip)),
      ),
    ),
  );

  static const double _corner = AppShapes.wellRadius;

  Future<void> _open(BuildContext anchor) => showAnchoredPopup<void>(
    anchor,
    label: 'color-strip-popup',
    width: SettingSourceButton.windowWidth,
    height:
        AnchoredPopupText.bodyPadding.vertical +
        _headerHeight +
        AnchoredPopupText.titleGap +
        _barHeight +
        _marksHeight +
        _rowGap +
        FieldSlider.defaultHeight,
    builder: (context, _) => _ColorStripEditor(
      title: title,
      strip: strip,
      rest: rest,
      onChanged: onChanged,
      onSettled: onSettled,
    ),
  );
}

/// [strip] from the left of its box to the right, in a well's corner and
/// edge.
class _StripPainter extends CustomPainter with RepaintOnProps {
  const _StripPainter(this.strip);

  final ColorStrip strip;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final shape = AppShapes.container(ColorStripButton._corner);
    final stops = strip.stops;
    canvas.drawPath(
      shape.getOuterPath(box),
      Paint()
        ..shader = LinearGradient(
          colors: [for (final stop in stops) Color(stop.color)],
          stops: [for (final stop in stops) stop.at],
        ).createShader(box),
    );
    canvas.drawPath(
      shape.getOuterPath(box.deflate(0.5)),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = AppColors.hairline,
    );
  }

  @override
  Object get props => strip;
}

const double _headerHeight = 24;
const double _barHeight = 24;
const double _marksHeight = handleGrabSide + 4;
const double _rowGap = 8;

/// What a strip of colours is laid in: its [title] with its reset, the strip,
/// its stops under it — and the colour and the place of the one stood on.
///
/// [onChanged] hears every step of a hand, [onSettled] that it let go: what
/// it sets follows the hand and is written down once an edit is done, as a
/// curve's window has it (`CurveEditor`).
class _ColorStripEditor extends StatefulWidget {
  const _ColorStripEditor({
    required this.title,
    required this.strip,
    required this.rest,
    required this.onChanged,
    required this.onSettled,
  });

  final String title;
  final ColorStrip strip;
  final ColorStrip rest;
  final ValueChanged<ColorStrip> onChanged;
  final VoidCallback onSettled;

  @override
  State<_ColorStripEditor> createState() => _ColorStripEditorState();
}

class _ColorStripEditorState extends State<_ColorStripEditor> {
  late List<ColorStop> _stops = List.of(widget.strip.stops);

  /// The stop the colour and the place are of: the last one a hand took.
  int _standing = 0;

  /// Of the one in the hand, dragged off the strip, the colour it had, for
  /// the hand to bring back.
  int? _offWith;

  ColorStrip get _strip => ColorStrip(List.unmodifiable(_stops));

  void _change(void Function() change) {
    setState(change);
    widget.onChanged(_strip);
  }

  void _reset() {
    _change(() {
      _stops = List.of(widget.rest.stops);
      _standing = 0;
    });
    widget.onSettled();
  }

  /// Its marks stand half a grab in from either end of the window, so the
  /// first and the last are taken whole.
  static const double _inset = handleGrabSide / 2;

  static Offset _onBar(Size box, ColorStop stop) => Offset(
    _inset + stop.at * (box.width - 2 * _inset),
    _barHeight + _marksHeight / 2,
  );

  static double _placeOf(Size box, Offset local) =>
      ((local.dx - _inset) / (box.width - 2 * _inset)).clamp(0.0, 1.0);

  /// The stop a press at [local] takes — the nearest of those whose mark
  /// takes it, and of two at one place the one after — or null.
  int? _stopAt(Size box, Offset local) {
    int? nearest;
    var least = double.infinity;
    for (final (at, stop) in _stops.indexed) {
      final mark = _onBar(box, stop);
      final far = (mark - local).distance;
      if (handleMarkTakes(HandleMarkShape.square, mark, local) &&
          far <= least) {
        (nearest, least) = (at, far);
      }
    }
    return nearest;
  }

  void _take(Size box, Offset local) {
    _offWith = null;
    final taken = _stopAt(box, local);
    if (taken == null) {
      _lay(_placeOf(box, local));
    } else {
      setState(() => _standing = taken);
    }
  }

  /// A stop [at] so far along, of [color] — of the colour the strip has
  /// there, where none is given —, in the hand.
  void _lay(double at, {int? color}) => _change(() {
    final after = _stops.indexWhere((stop) => stop.at > at);
    _standing = after < 0 ? _stops.length : after;
    _stops.insert(_standing, (at: at, color: color ?? _strip.colorAt(at)));
  });

  void _move(Size box, Offset local) {
    // Off the strip a stop comes out, as a curve's point does, and back over
    // it goes in again.
    const slack = 28.0;
    final off =
        local.dy < -slack || local.dy > _barHeight + _marksHeight + slack;
    final offWith = _offWith;
    if (offWith != null) {
      if (!off) {
        _offWith = null;
        _lay(_placeOf(box, local), color: offWith);
      }
      return;
    }
    if (off && _stops.length > 2) {
      _change(() {
        _offWith = _stops.removeAt(_standing).color;
        _standing = _standing.clamp(0, _stops.length - 1);
      });
      return;
    }
    _place(_placeOf(box, local));
  }

  /// The stop stood on [at] so far along, between the two beside it.
  void _place(double at) {
    final least = _standing == 0 ? 0.0 : _stops[_standing - 1].at;
    final most = _standing == _stops.length - 1
        ? 1.0
        : _stops[_standing + 1].at;
    final placed = at.clamp(least, most);
    if (placed != _stops[_standing].at) {
      _change(
        () => _stops[_standing] = (at: placed, color: _stops[_standing].color),
      );
    }
  }

  void _letGo() {
    _offWith = null;
    widget.onSettled();
  }

  @override
  Widget build(BuildContext context) {
    final standing = _stops[_standing];
    return Padding(
      key: const ValueKey<String>('color-strip-popup'),
      padding: AnchoredPopupText.bodyPadding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: _headerHeight,
            child: AnchoredPopupHeader(
              title: widget.title,
              trailing: ShapeReset(
                keyValue: 'color-strip-reset',
                onReset: _strip == widget.rest ? null : _reset,
              ),
            ),
          ),
          const SizedBox(height: AnchoredPopupText.titleGap),
          SizedBox(height: _barHeight + _marksHeight, child: _bar()),
          const SizedBox(height: _rowGap),
          Row(
            children: [
              ColorSwatchButton(
                keyValue: 'color-strip-color',
                color: standing.color,
                onChanged: (color) => _change(
                  () => _stops[_standing] = (at: standing.at, color: color),
                ),
                onSettled: widget.onSettled,
              ),
              const SizedBox(width: _rowGap),
              Expanded(
                child: FieldSlider.opacity(
                  key: const ValueKey<String>('color-strip-place'),
                  label: AppText.strings.trPosition,
                  value: standing.at,
                  onChanged: _place,
                  onChangeEnd: (_) => widget.onSettled(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bar() => LayoutBuilder(
    builder: (context, constraints) {
      final box = constraints.biggest;
      return OwningAxisGrip(
        key: const ValueKey<String>('color-strip-bar'),
        axis: null,
        configure: (recognizer) {
          recognizer.onStart = (details) => _take(box, details.localPosition);
          recognizer.onUpdate = (details) => _move(box, details.localPosition);
          recognizer.onEnd = (_) => _letGo();
        },
        child: MarkUnderHand<int>(
          takes: (local) => _stopAt(box, local),
          builder: (context, underHand) => Stack(
            children: [
              Positioned(
                left: _inset,
                right: _inset,
                top: 0,
                height: _barHeight,
                child: CustomPaint(painter: _StripPainter(_strip)),
              ),
              Positioned.fill(
                child: CustomPaint(
                  painter: _StopsPainter(
                    strip: _strip,
                    standing: _standing,
                    underHand: underHand,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// A strip's stops under it, each in its own colour: the one stood on ringed
/// in the accent.
class _StopsPainter extends CustomPainter with RepaintOnProps {
  _StopsPainter({
    required this.strip,
    required this.standing,
    required this.underHand,
  }) : super(repaint: underHand);

  final ColorStrip strip;
  final int standing;
  final ValueListenable<int?> underHand;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (at, stop) in strip.stops.indexed) {
      paintHandleMark(
        canvas,
        _ColorStripEditorState._onBar(size, stop),
        shape: HandleMarkShape.square,
        underHand: at == underHand.value,
        fill: Color(stop.color),
        ink: at == standing ? AppColors.accent : AppColors.text,
      );
    }
  }

  @override
  Object get props => (strip, standing);
}
