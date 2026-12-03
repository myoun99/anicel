import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

/// A button's list tells its opener when it closed with nothing chosen
/// ([showPanelFlyout]'s `onDismissed`) — the 색 편집 list ends its preview
/// there — and only then: not for a row chosen, not for a row's own
/// command, and not for a list that never opened.
void main() {
  late List<String> heard;

  Future<void> open(
    WidgetTester tester,
    List<PanelFlyoutEntry> entries,
  ) async {
    heard = [];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => TextButton(
                key: const ValueKey<String>('opener'),
                onPressed: () => showPanelFlyout(
                  context,
                  entries: entries,
                  onDismissed: () => heard.add('dismissed'),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('opener')));
    await tester.pumpAndSettle();
  }

  List<PanelFlyoutEntry> rows() => [
    PanelFlyoutItem(
      keyValue: 'row',
      label: 'row',
      onSelected: () => heard.add('chose'),
      actions: [
        PanelFlyoutRowAction(
          keyValue: 'row-command',
          icon: Icons.delete_outline,
          tooltip: 'Delete',
          onPressed: () => heard.add('command'),
        ),
      ],
    ),
  ];

  Finder key(String value) => find.byKey(ValueKey<String>(value));

  testWidgets('closed with nothing chosen, it says so once', (tester) async {
    await open(tester, rows());
    expect(key('row'), findsOneWidget, reason: '⛔premise: it opened');

    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(heard, ['dismissed']);
  });

  testWidgets('a row chosen is no dismissal', (tester) async {
    await open(tester, rows());
    await tester.tap(key('row'));
    await tester.pumpAndSettle();
    expect(heard, ['chose']);
  });

  testWidgets('a row\'s own command is no dismissal', (tester) async {
    await open(tester, rows());
    await tester.tap(key('row-command'));
    await tester.pumpAndSettle();
    expect(heard, ['command']);
  });

  testWidgets('a list with nothing in it does not open, and says nothing', (
    tester,
  ) async {
    await open(tester, const []);
    expect(find.byType(PopupMenuItem<PanelFlyoutItem>), findsNothing);
    expect(heard, isEmpty);
  });
}
