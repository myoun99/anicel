import 'package:flutter/services.dart';

/// The names of the Mac menu's items AppKit answers itself: hiding the app
/// and quitting it.
///
/// Flutter's menu copies each of them, name and all, off the menu the
/// runner's xib made (`FlutterMenuPlugin`, found there by its action), and
/// takes no name for it from Dart. So the runner is told the names in the
/// app's language, and puts them on the xib's items BEFORE the menu that
/// copies them is set: both go down the platform's one thread in the order
/// they are sent.
abstract final class MacMenuNames {
  /// Spelled again in `MainFlutterWindow.swift`;
  /// `the_mac_menu_is_named_by_the_app_test.dart` reads both.
  static const channel = MethodChannel('anicel/menu_names');
  static const sayMethod = 'sayNames';

  /// [names] by the action each item is found by: `'hide:'`, `'terminate:'`.
  static Future<void> say(Map<String, String> names) async {
    try {
      await channel.invokeMethod<void>(sayMethod, names);
    } on Exception {
      // A runner that hears no names: the items keep the xib's.
    }
  }
}
