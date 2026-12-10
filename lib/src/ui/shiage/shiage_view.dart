import 'package:flutter/foundation.dart';

import '../../models/layer_id.dart';
import '../../models/project_background.dart';
import '../../services/canvas_read_source.dart';
import '../../services/pixel_marks.dart';

/// What the finishing panel shows the canvas as — 🗣️I-213 (유저
/// 2026-12-10, 「시아게 기능용 패널」): the drawing in one colour, the paper
/// in another, and the pixels its checks look for marked ([PixelMark]).
///
/// 🚨SHOWN, NEVER WRITTEN. No pixel of a cel changes, nothing of it is
/// saved with the project, and what reads the picture — the eyedropper, a
/// fill, an export — reads it as it is: it is how the canvas is shown, as a
/// colour window's paper in flight is.
///
/// What its checks look at is asked as the eyedropper asks its own
/// ([source], 🗣️I-213-Q2: 「기본값은 지금 레이어. 이름도 스포이트같은거랑
/// 통일해서 표시 / 레이어 이렇게」).
@immutable
final class ShiageView {
  const ShiageView({
    this.oneColour = false,
    this.oneColourArgb = defaultOneColour,
    this.paper = false,
    this.paperArgb = defaultPaper,
    this.semiTransparent = false,
    this.traceColours = false,
    this.source = CanvasReadSource.layer,
  });

  /// The colour the drawing is shown in before anyone picks one — my call,
  /// not the user's: a dark one, a hole left unpainted shows the paper
  /// through it.
  static const int defaultOneColour = 0xFF303030;

  /// The paper shown before anyone picks one — my call too: a grey a white
  /// stands out on.
  static const int defaultPaper = 0xFF808080;

  /// The drawing in one colour ([oneColourArgb]), its alpha kept.
  final bool oneColour;
  final int oneColourArgb;

  /// The paper in [paperArgb]; off, as the project holds it.
  final bool paper;
  final int paperArgb;

  /// Every semi-transparent pixel marked ([semiTransparentMark]).
  final bool semiTransparent;

  /// Every pixel of a pure trace colour marked ([traceColourMark]).
  final bool traceColours;

  /// What the checks look at: the layer drawn on, or all that shows.
  final CanvasReadSource source;

  /// [paper] as the canvas shows it.
  ProjectBackground paperOver(ProjectBackground held) =>
      paper ? ProjectBackground.color(paperArgb) : held;

  /// How a screen shows its rows under this view, with [activeLayerId] the
  /// row stood on — null where no view of the rows is on, so a page shows
  /// them as it always has (and keys the picture it always has).
  ShiageLook? lookOver(LayerId? activeLayerId) =>
      oneColour || semiTransparent || traceColours
      ? ShiageLook._(
          this,
          activeLayerId: source == CanvasReadSource.layer
              ? activeLayerId
              : null,
        )
      : null;

  ShiageView copyWith({
    bool? oneColour,
    int? oneColourArgb,
    bool? paper,
    int? paperArgb,
    bool? semiTransparent,
    bool? traceColours,
    CanvasReadSource? source,
  }) => ShiageView(
    oneColour: oneColour ?? this.oneColour,
    oneColourArgb: oneColourArgb ?? this.oneColourArgb,
    paper: paper ?? this.paper,
    paperArgb: paperArgb ?? this.paperArgb,
    semiTransparent: semiTransparent ?? this.semiTransparent,
    traceColours: traceColours ?? this.traceColours,
    source: source ?? this.source,
  );

  @override
  bool operator ==(Object other) =>
      other is ShiageView &&
      other.oneColour == oneColour &&
      other.oneColourArgb == oneColourArgb &&
      other.paper == paper &&
      other.paperArgb == paperArgb &&
      other.semiTransparent == semiTransparent &&
      other.traceColours == traceColours &&
      other.source == source;

  @override
  int get hashCode => Object.hash(
    oneColour,
    oneColourArgb,
    paper,
    paperArgb,
    semiTransparent,
    traceColours,
    source,
  );
}

/// How a screen shows the rows of a frame under a [ShiageView] — part of
/// the page the frame is drawn on (`FramePage`), so a picture shown so is
/// another picture than the one a file, an export or a fill reads.
@immutable
final class ShiageLook {
  const ShiageLook._(this._view, {required this.activeLayerId});

  final ShiageView _view;

  /// The row stood on, where the view looks at it alone; null where it
  /// looks at all that shows — a row stood on elsewhere is the same look.
  final LayerId? activeLayerId;

  /// Whether the view looks at a row of [layer] ([layersReadBy], the
  /// eyedropper's law).
  bool looks(LayerId? layer) =>
      layersReadBy(_view.source, activeLayerId)?.contains(layer) ?? true;

  /// The colour a row it looks at is shown in — null, its own.
  int? get oneColour => _view.oneColour ? _view.oneColourArgb : null;

  /// The marks laid over each row it looks at, in this order.
  List<PixelMark> get marks => [
    if (_view.semiTransparent) semiTransparentMark,
    if (_view.traceColours) traceColourMark,
  ];

  @override
  bool operator ==(Object other) =>
      other is ShiageLook &&
      other.oneColour == oneColour &&
      other._view.semiTransparent == _view.semiTransparent &&
      other._view.traceColours == _view.traceColours &&
      other._view.source == _view.source &&
      other.activeLayerId == activeLayerId;

  @override
  int get hashCode => Object.hash(
    oneColour,
    _view.semiTransparent,
    _view.traceColours,
    _view.source,
    activeLayerId,
  );
}
