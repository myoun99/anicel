import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/widgets/lifting_button.dart';

/// The tab of the panel [tabId], as what one drags it by: the whole of it
/// (`LiftingButton`) — none while that panel's tab lifts nothing.
///
/// ⚠️By what it carries and not by the button's key: the bottom group's tabs
/// wear keys of their own.
Finder panelTabToLift(String tabId) => find.byWidgetPredicate(
  (widget) =>
      widget is LiftingButton<PanelsInHand> &&
      !widget.data.wholeGroup &&
      widget.data.front == tabId,
);

/// Whatever in [button] is dragged out of itself to move it.
Finder liftIn(Finder button) => find.descendant(
  of: button,
  matching: find.byWidgetPredicate((widget) => widget is LiftingButton),
);
