import 'package:flutter/foundation.dart';

import '../../core/once_a_microtask.dart';
import '../../services/command.dart';
import '../canvas/landed_now.dart';
import '../canvas/text/cel_text_session.dart' show CelTextShown;
import '../canvas/text/cel_text_tool.dart';

/// THE TEXT TOOL'S CHANNEL (R9-rest): how the rest of the app reaches the
/// text the canvas is holding — the tool settings, which show and change
/// it (유저 2026-10-02: 「선택해서 그 상태에서 도구설정에서 폰트바꾸면 해당
/// 텍스트박스 설정 자동으로 바꿈」), the keys that let go of it or delete
/// it, and whoever has to see it landed before they act: a step of history
/// about to be taken, a project going off screen, a save.
///
/// The app's, like the selection's channel (`CanvasSelectionCommands`):
/// the main canvas binds the hand it holds texts with while it is mounted,
/// a sheet its own once a press takes it up ([takeUp]), and with nothing
/// bound every question answers 「nothing」 and every verb does nothing.
class CelTextCommands extends ChangeNotifier {
  /// Every hand bound, the one taken up last at the end.
  final List<CelTextTool> _hands = [];

  CelTextTool? get _tool => _hands.lastOrNull;

  /// The hand taken up last — null with none bound.
  CelTextTool? get tool => _tool;

  /// What landing a text takes WITH it, as one step of history: [landing]
  /// — the text set on its cel — and the registering, with the project, of
  /// the faces its letters are written in ([families]; R9-rest). Stood here
  /// by whoever holds both the fonts and the project on screen (the
  /// workspace); null where nobody registers, and a landing is then itself.
  ///
  /// It rides this channel because the channel is what already runs from
  /// the window to the hand: a second way down would be the same four
  /// widgets handing one more thing on.
  Command Function(Command landing, Set<String> families)? landingWith;

  /// Binds [tool]: its changes are this channel's from now on.
  void bind(CelTextTool tool) {
    if (identical(_tool, tool)) {
      return;
    }
    _hear(null);
    _hands
      ..remove(tool)
      ..add(tool);
    _hear(tool);
    _tellOfTheHand();
  }

  /// [tool] is pressed: what another hand holds lands, and this one is the
  /// app's.
  void takeUp(CelTextTool tool) {
    if (identical(_tool, tool)) {
      return;
    }
    _tool?.confirm();
    bind(tool);
  }

  /// Lets go of [tool] — a no-op for one that is not bound — and is the
  /// hand's before it again: a sheet going away leaves the canvas its own.
  void unbind(CelTextTool tool) {
    final heard = identical(_tool, tool);
    if (heard) {
      _hear(null);
    }
    if (_hands.remove(tool) && heard) {
      _hear(_tool);
      _tellOfTheHand();
    }
  }

  CelTextTool? _heard;

  void _hear(CelTextTool? tool) {
    _heard
      ?..removeListener(notifyListeners)
      ..shownInHand.removeListener(_relayShown);
    _heard = tool
      ?..addListener(notifyListeners)
      ..shownInHand.addListener(_relayShown);
  }

  /// What the text in hand shows — the bound hand's
  /// ([CelTextTool.shownInHand]), and nothing with none bound.
  ///
  /// 🚨A CARRY IS TOLD HERE AND NOT ON THIS CHANNEL. The hand tells of no
  /// sample of a carry (F-344: a carry is no other text) — only that what
  /// it shows is another. So whoever shows WHERE the text stands hears it
  /// here: the settings' X and Y, which follow a text carried as the
  /// transform tool's follow its box (`CanvasSelectionCommands
  /// .liveTransformValues`; 유저 2026-09-18, F-164: 「변형중에 툴도구의 X,Y값
  /// 같은거 실시간으로 바뀌게해주고. 무겁지 않을 구조로 패널리빌드하지말고
  /// 글자만 바꾸게」).
  ValueListenable<CelTextShown?> get shownInHand => _shownInHand;
  final ValueNotifier<CelTextShown?> _shownInHand = ValueNotifier(null);

  void _relayShown() => _shownInHand.value = _tool?.shownInHand.value;

  bool _disposed = false;

  /// Tells that another hand is bound — or none — ONCE THIS TURN IS OVER,
  /// and once for however many bindings the turn held.
  ///
  /// 🚨A CANVAS BINDS ITS HAND AS IT MOUNTS and lets go of it as it goes
  /// (`_CanvasPanelText`) — in the middle of a build. Told at once, whoever
  /// listens — the tool settings, in another panel — is marked to build
  /// while the framework is building, and the framework refuses: another
  /// project's tab coming on screen threw (2026-10-07, found by the first
  /// test that opened one with the settings up). The selection's channel
  /// answers the same way, for the same reason
  /// (`CanvasSelectionCommands.notifySessionChanged`).
  ///
  /// ⚠️Only the BINDING is told late. What the bound hand itself tells of
  /// is told at once ([bind]'s listener).
  void _tellOfTheHand() => _handTold.ask();

  late final _handTold = OnceAMicrotask(() {
    if (!_disposed) {
      _relayShown();
      notifyListeners();
    }
  });

  /// Whether a text is in hand.
  bool get holdsText => _tool?.session != null;

  /// Whether the text in hand is held by its letters — the keyboard is
  /// then typing into it.
  bool get typing => _tool?.letters != null;

  /// Whether anything is in hand or still owed a landing.
  bool get holdsAnything => _hands.any((hand) => hand.holdsAnything);

  /// Lands what is in hand and lets go of it — Esc with a text held by its
  /// box, and what a project going off screen asks.
  void confirm() => _tool?.confirm();

  /// Lands everything as it is shown, now — what a step of history asks
  /// before it is taken, and a walk at its door.
  void landNow() {
    for (final hand in [..._hands]) {
      hand.landNow();
    }
  }

  /// Every hand's [CelTextTool.landForASave].
  LandedNow landForASave() {
    final all = [for (final hand in _hands) hand.landForASave()];
    final coming = [for (final each in all) ?each.coming];
    return (
      landed: all.any((each) => each.landed),
      coming: coming.isEmpty ? null : Future.wait(coming),
    );
  }

  /// Takes the text in hand off its cel.
  void deleteText() => _tool?.deleteText();

  /// Turns the text in hand into its cel's drawing
  /// ([CelTextTool.turnIntoDrawing]).
  void turnIntoDrawing() => _tool?.turnIntoDrawing();

  /// Whether the text held by its box has a step to take back — the box's
  /// own, while it is held ([CelTextTool.stepBack], F-377).
  bool get canStepBack => _tool?.canStepBack ?? false;

  void stepBack() => _tool?.stepBack();

  /// Whether the letters being typed have a step to take back — and to put
  /// back ([CelTextEditingController]).
  bool get canUndoLetters => _tool?.letters?.canUndo ?? false;
  bool get canRedoLetters => _tool?.letters?.canRedo ?? false;

  void undoLetters() => _tool?.letters?.undo();
  void redoLetters() => _tool?.letters?.redo();

  @override
  void dispose() {
    _disposed = true;
    _hear(null);
    _hands.clear();
    _shownInHand.dispose();
    super.dispose();
  }
}
