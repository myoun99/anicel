import 'package:anicel/src/ui/dialogs/open_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// A PAGE THAT DID NOT OPEN IS TOLD (관제 2026-12-20, card the-news-shows-
/// pictures-and-a-draft-the-user-publishes: 「조용히 실패하지 말 것」): the
/// system says so in two ways, and either is one answer.
void main() {
  const launcher = MethodChannel('plugins.flutter.io/url_launcher');
  final page = Uri.parse('https://example.com/page');

  void systemSays(WidgetTester tester, Future<Object?> Function() answer) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      launcher,
      (_) => answer(),
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        launcher,
        null,
      ),
    );
  }

  testWidgets('it opened', (tester) async {
    systemSays(tester, () async => true);
    expect(await openInBrowser(page), isTrue);
  });

  testWidgets('it says no', (tester) async {
    systemSays(tester, () async => false);
    expect(await openInBrowser(page), isFalse);
  });

  testWidgets('it throws', (tester) async {
    systemSays(
      tester,
      () async => throw PlatformException(code: 'ACTIVITY_NOT_FOUND'),
    );
    expect(await openInBrowser(page), isFalse);
  });
}
