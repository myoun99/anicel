import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart' show BuildContext;

import '../brush/brush_tool_state.dart' show CanvasTool;
import '../brush/paint_tool_state_notifier.dart';
import '../brush/temporary_tool.dart';
import '../widgets/over_the_page.dart';

/// THE APP'S EYEDROPPER IN A COLOUR WINDOW'S HAND.
///
/// 🗣️I-235-Q1 (유저 2026-12-22): 「색고르기창에 스포이트버튼도 추가. 그거누르면
/// 스포이트 도구로 색 고르기 가능. 최대한 기존재료로 법 통일하면서.
/// 색고르기창의 스포이트는 모든 색고르기창에 등장해도됨.」
///
/// ⛔Not a second eyedropper. The window takes the TOOL up as a held key does
/// ([TemporaryTool]) and puts it down as it closes; the canvas samples, shows
/// its swatch and follows a drag as it always does. Two things only are the
/// window's: the colour picked goes to it rather than to the brush
/// ([taker]), and a press on the canvas passes it by ([reaches]) — a press
/// anywhere else outside closes it, as ever.
///
/// ⚠️App-wide and static, as the view's hold is (`CanvasViewHold`): the tool
/// is the app's, and a window opened from a list stands on a route of its
/// own, under nothing the canvas could hand it through.
abstract final class LentEyedropper {
  static EyedropperLender? _lender;
  static ValueChanged<int>? _taker;

  /// Whether a window holds it: taken up, and still the tool in hand.
  static ValueListenable<bool> get out => _out;
  static final ValueNotifier<bool> _out = ValueNotifier<bool>(false);

  /// Whether a canvas is there to pick from.
  static bool get canLend => _lender != null;

  /// Where a pick goes instead of the brush — null while no window holds it.
  static ValueChanged<int>? get taker => _taker;

  /// [color] picked: the window's that holds it, or [brush]'s — on every
  /// panel a colour is picked off.
  static void picked(int color, {required ValueChanged<int> brush}) =>
      (_taker ?? brush)(color);

  static void lendFrom(EyedropperLender lender) => _lender = lender;

  static void stopLendingFrom(EyedropperLender lender) {
    if (identical(_lender, lender)) {
      _letGo();
      _lender = null;
    }
  }

  /// The eyedropper in hand, every colour it picks handed to [taker].
  static void takeUp(ValueChanged<int> taker) {
    final lender = _lender;
    if (lender == null) {
      return;
    }
    lender.hold.hold(CanvasTool.eyedropper);
    _taker = taker;
    _out.value = true;
    lender.tools.addListener(_followTheTool);
  }

  /// The tool it was taken up over, back in hand. Nothing where no window
  /// holds it.
  static void putDown() {
    final lender = _lender;
    if (lender == null || _taker == null) {
      return;
    }
    _letGo();
    lender.hold.release(keep: false);
  }

  /// Another tool come to hand — a held key let go, the pen turned over —
  /// is not the window's: a press on the canvas would draw with it.
  static void _followTheTool() {
    if (_lender?.tools.value.tool != CanvasTool.eyedropper) {
      _letGo();
    }
  }

  static void _letGo() {
    _lender?.tools.removeListener(_followTheTool);
    _taker = null;
    _out.value = false;
  }

  /// What marks the ground the eyedropper picks on, in a hit path: the
  /// tools' own layer of the canvas, under every control over it.
  static const Object ground = _Ground();

  /// Hands a press at [position] in [window]'s box to the page under it,
  /// where the eyedropper is out and what the hand is on is its [ground] —
  /// whether it did.
  ///
  /// 📐By the HIT PATH and not by a rectangle, as playback's hole is
  /// (`PlaybackActuationGate`): a panel, a pill or a window over the canvas
  /// is not the canvas.
  static bool reaches(
    BoxHitTestResult result,
    RenderBox window,
    Offset position,
  ) {
    final global = window.localToGlobal(position);
    final page = _out.value ? _lender!._pageBeside(window) : null;
    if (page == null || OverThePage.at(global)) {
      return false;
    }
    final met = BoxHitTestResult();
    page.hitTest(met, position: page.globalToLocal(global));
    if (!met.path.any(
      (entry) => switch (entry.target) {
        RenderMetaData(:final metaData) => identical(metaData, ground),
        _ => false,
      },
    )) {
      return false;
    }
    result.addWithPaintTransform(
      transform: page.getTransformTo(window),
      position: position,
      hitTest: (result, position) => page.hitTest(result, position: position),
    );
    // Not the page's own word: a shell around the canvas answers no for all
    // it holds, though what it holds was met (the gate's hole, again).
    return true;
  }
}

class _Ground {
  const _Ground();
}

/// The canvas that lends its eyedropper: the app's [tools], switched through
/// [hold], and where it is mounted ([context]).
class EyedropperLender {
  EyedropperLender({
    required this.tools,
    required ToolHoldMemory memory,
    required this.context,
  }) : hold = TemporaryTool.over(tools, memory: memory);

  final PaintToolStateNotifier tools;
  final TemporaryTool hold;
  final BuildContext context;

  /// The page the canvas stands on, as [window]'s neighbour in the overlay
  /// they share: the canvas's outermost box that [window] is not in.
  RenderBox? _pageBeside(RenderBox window) {
    final shared = <RenderObject>{};
    for (RenderObject? at = window; at != null; at = at.parent) {
      shared.add(at);
    }
    for (var at = context.findRenderObject(); at != null; at = at.parent) {
      if (shared.contains(at.parent)) {
        return at is RenderBox ? at : null;
      }
    }
    return null;
  }
}
