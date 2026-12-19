// The menu bar at the top of a Mac's screen: the app's own menu and no other,
// in the app's language, its Preferences going where the action's key goes.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/main.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/native/mac_menu_names.dart';
import 'package:anicel/src/ui/menu/mac_menu_bar.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_presets.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

/// One item as the Mac was handed it.
typedef Item = Map<Object?, Object?>;

/// What the runner was told, in the order it was told.
class Told {
  /// 'names' and 'menus', as they came.
  final order = <String>[];
  Map<Object?, Object?> names = const {};
  List<Item> bar = const [];

  static List<Item> _under(Item item) => [
    for (final child in item['children'] as List<Object?>? ?? const [])
      child! as Item,
  ];

  /// Every item under the bar's menus, lines left out.
  List<Item> get items => [
    for (final menu in bar)
      for (final item in _under(menu))
        if (item['isDivider'] != true) item,
  ];

  /// The bar's titles, and under each the names of the app's own items —
  /// one AppKit answers comes without a name.
  Map<String, List<String>> get words => {
    for (final menu in bar)
      menu['label']! as String: [
        for (final item in _under(menu))
          if (item['label'] case final String label) label,
      ],
  };

  Item named(String label) =>
      items.singleWhere((item) => item['label'] == label);
}

Told listen(WidgetTester tester) {
  final told = Told();
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.menu, (call) async {
    if (call.method == 'Menu.setMenus') {
      final bar = (call.arguments as Map<Object?, Object?>)['0']!;
      told
        ..order.add('menus')
        ..bar = [for (final menu in bar as List<Object?>) menu! as Item];
    }
    return null;
  });
  messenger.setMockMethodCallHandler(MacMenuNames.channel, (call) async {
    expect(call.method, MacMenuNames.sayMethod);
    told
      ..order.add('names')
      ..names = call.arguments as Map<Object?, Object?>;
    return null;
  });
  addTearDown(() {
    messenger
      ..setMockMethodCallHandler(SystemChannels.menu, null)
      ..setMockMethodCallHandler(MacMenuNames.channel, null);
  });
  return told;
}

/// Presses [label] as the Mac says it was pressed.
Future<void> press(WidgetTester tester, Told told, String label) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.menu.name,
    SystemChannels.menu.codec.encodeMethodCall(
      MethodCall('Menu.selectedCallback', told.named(label)['id']),
    ),
    (_) {},
  );
  await tester.pump();
}

/// The bar over [body], what it runs told to [ran].
Widget editor({
  required EditorShortcutBindings bindings,
  required List<String> ran,
  Widget body = const SizedBox(),
}) => MaterialApp(
  home: EditorShortcutScope(
    bindings: bindings,
    child: Scaffold(
      body: MacMenuBar(invoke: ran.add, child: body),
    ),
  ),
);

void speak(AppLanguage language) => AppText.settings.value = AppText
    .settings
    .value
    .copyWith(programLanguage: language);

void main() {
  final onAMac = TargetPlatformVariant.only(TargetPlatform.macOS);

  late EditorShortcutBindings bindings;
  late List<String> ran;
  setUp(() {
    final before = AppText.settings.value;
    addTearDown(() => AppText.settings.value = before);
    speak(AppLanguage.en);
    // The registry's own keys: an install opens on Clip Studio's, which has
    // one for Preferences.
    bindings = EditorShortcutBindings()..setPreset(ShortcutPreset.anicel);
    addTearDown(bindings.dispose);
    ran = [];
  });

  testWidgets('it is the app\'s one menu — Preferences, hide, quit — in the '
      'app\'s language, and anew as that changes: what AppKit answers is '
      'named before the menu that copies it', (tester) async {
    final told = listen(tester);
    await tester.pumpWidget(editor(bindings: bindings, ran: ran));
    for (final language in AppLanguage.values) {
      told.order.clear();
      speak(language == AppLanguage.en ? AppLanguage.ja : AppLanguage.en);
      speak(language);
      await tester.pump();

      final s = AppStrings.of(language);
      expect(told.words, {
        'Anicel': [editorActionLabel(EditorActionIds.preferences)],
      }, reason: language.name);
      expect(told.items, hasLength(3), reason: language.name);
      expect(told.names, {
        'hide:': s.macMenuHide,
        'terminate:': s.macMenuQuit,
      }, reason: language.name);
      expect(told.order.last, 'menus', reason: language.name);
      expect(
        told.order.lastIndexOf('names'),
        lessThan(told.order.lastIndexOf('menus')),
        reason: language.name,
      );
    }
  }, variant: onAMac);

  testWidgets('Preferences goes down the funnel — and is out while a window '
      'covers the editor: the bar is no way round it', (tester) async {
    final told = listen(tester);
    await tester.pumpWidget(editor(bindings: bindings, ran: ran));
    final label = editorActionLabel(EditorActionIds.preferences);
    expect(told.named(label)['enabled'], isTrue);

    final editing = tester.element(find.byType(MacMenuBar));
    unawaited(
      showDialog<void>(
        context: editing,
        builder: (_) => const Dialog(child: Text('over it')),
      ),
    );
    await tester.pumpAndSettle();
    expect(told.named(label)['enabled'], isFalse);

    Navigator.of(editing).pop();
    await tester.pumpAndSettle();
    expect(told.named(label)['enabled'], isTrue);
    await press(tester, told, label);
    expect(ran, [EditorActionIds.preferences]);
  }, variant: onAMac);

  testWidgets('Preferences wears its action\'s key as it is now — or the '
      'Mac\'s own, while nothing of the app\'s has it — and never a bare '
      'letter', (tester) async {
    final told = listen(tester);
    await tester.pumpWidget(editor(bindings: bindings, ran: ran));
    const meta = 1;
    (Object?, Object?) key() {
      final item = told.named(editorActionLabel(EditorActionIds.preferences));
      return (item['shortcutTrigger'], item['shortcutModifiers']);
    }

    Future<void> bind(String id, SingleActivator activator) async {
      bindings.setActivators(id, [activator]);
      await tester.pump();
    }

    const none = (null, null);
    const ofTheMac = SingleActivator(LogicalKeyboardKey.comma, meta: true);
    final comma = LogicalKeyboardKey.comma.keyId;
    expect(key(), (comma, meta));

    await bind(EditorActionIds.redo, ofTheMac);
    expect(key(), none);

    await bind(
      EditorActionIds.preferences,
      const SingleActivator(LogicalKeyboardKey.keyK, meta: true),
    );
    expect(key(), (LogicalKeyboardKey.keyK.keyId, meta));

    await bind(
      EditorActionIds.preferences,
      const SingleActivator(LogicalKeyboardKey.keyK),
    );
    expect(key(), none);
  }, variant: onAMac);

  testWidgets('the editor built again hands the Mac no new menu bar — an '
      'open one would close', (tester) async {
    final told = listen(tester);
    await tester.pumpWidget(editor(bindings: bindings, ran: ran));
    expect(told.order, isNotEmpty);
    told.order.clear();
    final later = <String>[];
    await tester.pumpWidget(editor(bindings: bindings, ran: later));
    expect(told.order, isEmpty);
    await press(tester, told, editorActionLabel(EditorActionIds.preferences));
    expect(ran, isEmpty);
    expect(later, [EditorActionIds.preferences]);
  }, variant: onAMac);

  testWidgets('the editor gone takes its bar with it: no item is left to '
      'run what is no more', (tester) async {
    final told = listen(tester);
    await tester.pumpWidget(editor(bindings: bindings, ran: ran));
    expect(told.bar, isNotEmpty);
    await tester.pumpWidget(const SizedBox());
    expect(told.bar, isEmpty);
  }, variant: onAMac);

  testWidgets('no other platform is handed one', (tester) async {
    final told = listen(tester);
    await tester.pumpWidget(
      editor(bindings: bindings, ran: ran, body: const Text('the editor')),
    );
    speak(AppLanguage.ja);
    await tester.pump();
    expect(told.order, isEmpty);
    expect(find.text('the editor'), findsOneWidget);
  }, variant: TargetPlatformVariant.all(excluding: {TargetPlatform.macOS}));

  testWidgets('the app has it, and its Preferences opens the app\'s', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final told = listen(tester);
    await tester.pumpWidget(const AnicelApp());
    await tester.pumpAndSettle();
    await press(tester, told, editorActionLabel(EditorActionIds.preferences));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('preferences-dialog')),
      findsOneWidget,
    );
  }, variant: onAMac);
}
