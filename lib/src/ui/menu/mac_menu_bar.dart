import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../native/mac_menu_names.dart';
import '../shortcuts/editor_action_registry.dart';
import '../shortcuts/editor_shortcut_scope.dart';
import '../text/app_strings.dart';

/// The menu bar at the top of a Mac's screen, in the app's language: the
/// app's own menu, and no other. [child] alone on every other platform.
///
/// 🗣️유저 2026-12-19 (the-mac-menu-bar-is-flutters-english-template-Q2):
/// 「「Anicel」 하나만 남긴다」 — the Mac draws the bar and no app can take it
/// away, so what is left is the least of one: Preferences, hiding and
/// quitting. 「다른 플랫폼 통일적이지 않으니까」 (Q1): everything else is in
/// the app's own menus and keys, as on every platform. ⛔No Edit, View,
/// Window or Help beside it.
///
/// ↩️It was the one Flutter makes a Mac app with: English in every
/// language, a Preferences that was wired to nothing, and finding,
/// spelling, substitutions and speech, which nothing in the app answers.
///
/// Preferences is its action: it goes to [invoke], the funnel its key goes
/// to, and wears the action's own name and key. Hiding and quitting stay
/// AppKit's, so the app quits whatever Dart is at, and only their names are
/// the app's ([MacMenuNames]).
class MacMenuBar extends StatefulWidget {
  const MacMenuBar({super.key, required this.invoke, required this.child});

  final void Function(String actionId) invoke;

  final Widget child;

  @override
  State<MacMenuBar> createState() => _MacMenuBarState();
}

class _MacMenuBarState extends State<MacMenuBar> {
  ModalRoute<void>? _route;

  static bool get _onAMac => defaultTargetPlatform == TargetPlatform.macOS;

  @override
  void initState() {
    super.initState();
    AppText.settings.addListener(_set);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _set();
  }

  @override
  void dispose() {
    AppText.settings.removeListener(_set);
    if (_onAMac) {
      WidgetsBinding.instance.platformMenuDelegate.clearMenus();
    }
    super.dispose();
  }

  /// Hands the Mac the menu bar — where what it says changes, and never in
  /// [build]: each time is a whole new bar, and one that is open closes.
  ///
  /// ⛔Not through Flutter's [PlatformMenuBar]: the first time it is built
  /// again it hands the bar over once more, the same one, for it compares
  /// with what it was never told (`descendants`, empty till then).
  void _set() {
    if (!_onAMac) {
      return;
    }
    final strings = AppText.strings;
    unawaited(
      MacMenuNames.say({
        'hide:': strings.macMenuHide,
        'terminate:': strings.macMenuQuit,
      }),
    );
    WidgetsBinding.instance.platformMenuDelegate.setMenus([
      PlatformMenu(
        // The Mac writes the app's name over the first menu's, whatever it
        // is called.
        label: 'Anicel',
        menus: [
          PlatformMenuItemGroup(members: [_preferences()]),
          const PlatformMenuItemGroup(
            members: [
              PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hide),
            ],
          ),
          const PlatformMenuItemGroup(
            members: [
              PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.quit),
            ],
          ),
        ],
      ),
    ]);
  }

  /// Out while a window covers the editor: that window takes the pointer
  /// and the keys, and the menu bar is no way round it.
  PlatformMenuItem _preferences() => PlatformMenuItem(
    label: editorActionLabel(EditorActionIds.preferences),
    shortcut: _preferencesKey(),
    onSelected: _route?.isCurrent ?? true
        ? () => widget.invoke(EditorActionIds.preferences)
        : null,
  );

  /// The key written beside it: its action's own first one, or the ⌘, every
  /// Mac app has for it, where it has none and no action of the app's has
  /// taken that.
  ///
  /// ⛔Only one with ⌘ or ⌃ in it. The Mac takes a menu's key before the
  /// text does where the app leaves it, and a bare letter is a letter.
  SingleActivator? _preferencesKey() {
    final bindings = EditorShortcutScope.maybeOf(context);
    final key = bindings?.primaryActivatorFor(EditorActionIds.preferences);
    if (key != null) {
      return key.meta || key.control ? key : null;
    }
    const ofTheMac = SingleActivator(LogicalKeyboardKey.comma, meta: true);
    final taken =
        bindings?.definitions.any(
          (definition) => bindings.holds(definition.id, ofTheMac),
        ) ??
        false;
    return taken ? null : ofTheMac;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
