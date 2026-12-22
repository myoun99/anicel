import 'package:flutter/widgets.dart';

import '../../models/layer_color.dart';
import '../../models/layer_effect.dart' show EffectKind;
import '../../models/layer_id.dart';
import '../text/app_strings.dart' show AppText;
import '../text/model_vocabulary.dart';
import '../theme/app_theme.dart' show AppColors, AppShapes;
import '../widgets/icon_button_box.dart' show FaceGround;
import '../widgets/rail_glyph_button.dart' show RailPlateButton;
import '../widgets/swatch_dot.dart';

/// Which of a layer colour's two a button and its window are for.
enum LayerColorOf {
  main,
  sub;

  /// What names it, in the app's language.
  String get label =>
      EffectKind.layerColor.parameters[index].labelFor(AppText.language);

  int read(LayerColor color) => switch (this) {
    main => color.main,
    sub => color.sub,
  };

  /// [argb] picked for it, the other kept.
  ({int? main, int? sub}) picked(int argb) => switch (this) {
    main => (main: argb, sub: null),
    sub => (main: null, sub: argb),
  };
}

/// Opens the window of one of a row's two colours, anchored on
/// [anchorContext].
typedef LayerColorOpener =
    void Function(
      BuildContext anchorContext,
      LayerId layerId,
      LayerColorOf ofThePair,
    );

/// A row's KIND BUTTON with the two colours the row shows in as dots over
/// its glyph's foot, the layer colour left and the sub colour right — each a
/// button that opens its colour's window.
///
/// 🗣️a-row-shows-in-one-colour (유저 2026-12-20): 「레이어컬러랑 서브컬러
/// 두개니까 동그란 위젯 두개달도록. 지금처럼 아래방향이고 왼쪽(레이어컬러)
/// 오른쪽(서브컬러). 그리고 그 버튼으로도 색 바꿀수있게 누르면 공용
/// 컬러휠패널 열리게」. ↩️One dot, the layer colour's, drawn by the glyph.
///
/// ⛔It takes no room: the dots lie in the kind's own slot, so a row that
/// shows in a colour stands as it stood. A dot is small and a finger is not,
/// so what is pressed is the whole quarter of the slot under it — the glyph
/// keeps the upper half.
class LayerColorDots extends StatelessWidget {
  const LayerColorDots({
    super.key,
    required this.axis,
    required this.keyPrefix,
    required this.idValue,
    required this.color,
    required this.onOpen,
    required this.child,
  });

  /// The strip the slot is one of, along a rail's row or down a sheet's
  /// header: a header stretches its cells across the column, the kind
  /// button with them, and a row does not.
  final Axis axis;

  /// As the kind button's own ([child]'s).
  final String keyPrefix;
  final String idValue;

  final LayerColor color;

  /// Null where nothing answers a press: the dots show, and are dead.
  final void Function(BuildContext anchorContext, LayerColorOf ofThePair)?
  onOpen;

  /// The kind button.
  final Widget child;

  static const double _dot = 8;

  /// The clear edge round each dot: the ground the glyph stands on, one
  /// plate under the two — a ring round each left specks of the glyph
  /// between them.
  static const double _clear = 1;
  static const double _across = _dot + _clear * 2;

  @override
  Widget build(BuildContext context) => SizedBox.expand(
    child: Stack(
      alignment: Alignment.center,
      children: [
        switch (axis) {
          Axis.horizontal => child,
          Axis.vertical => SizedBox(width: double.infinity, child: child),
        },
        Positioned.fill(
          child: FractionallySizedBox(
            alignment: Alignment.bottomCenter,
            heightFactor: 0.5,
            child: Align(
              alignment: Alignment.topCenter,
              child: Container(
                width: _across * 2,
                height: _across,
                decoration: ShapeDecoration(
                  shape: AppShapes.container(_across / 2),
                  color: FaceGround.of(context) ?? AppColors.surface,
                ),
              ),
            ),
          ),
        ),
        for (final (ofThePair, corner) in const [
          (LayerColorOf.main, Alignment.bottomLeft),
          (LayerColorOf.sub, Alignment.bottomRight),
        ])
          Positioned.fill(
            child: FractionallySizedBox(
              alignment: corner,
              widthFactor: 0.5,
              heightFactor: 0.5,
              child: _LayerColorDot(
                name: '$keyPrefix-layer-color-${ofThePair.name}-$idValue',
                tooltip: ofThePair.label,
                color: Color(ofThePair.read(color)),
                towardTheGlyph: Alignment(-corner.x, -corner.y),
                onOpen: switch (onOpen) {
                  final open? => (anchor) => open(anchor, ofThePair),
                  null => null,
                },
              ),
            ),
          ),
      ],
    ),
  );
}

/// One of [LayerColorDots]: its quarter of the slot, the dot in the corner
/// of it that is the slot's middle.
class _LayerColorDot extends StatelessWidget {
  const _LayerColorDot({
    required this.name,
    required this.tooltip,
    required this.color,
    required this.towardTheGlyph,
    required this.onOpen,
  });

  final String name;
  final String tooltip;
  final Color color;
  final Alignment towardTheGlyph;
  final void Function(BuildContext anchorContext)? onOpen;

  @override
  Widget build(BuildContext context) => RailPlateButton(
    name: name,
    tooltip: tooltip,
    onPressed: switch (onOpen) {
      final open? => () => open(context),
      null => null,
    },
    shape: AppShapes.container(AppShapes.wellRadius),
    child: Align(
      alignment: towardTheGlyph,
      child: Padding(
        padding: const EdgeInsets.all(LayerColorDots._clear),
        child: SwatchDot(color, extent: LayerColorDots._dot),
      ),
    ),
  );
}
