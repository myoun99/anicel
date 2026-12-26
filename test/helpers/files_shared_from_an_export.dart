import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/share_sheet.dart';

/// The export window's 「공유」, on a phone and a tablet.
final shareButton = find.byKey(const ValueKey<String>('export-share-button'));

/// Whether [shareButton] can be pressed.
bool shareLive(WidgetTester tester) =>
    tester.widget<TextButton>(shareButton).onPressed != null;

/// The files the share window is opened with as the export window's 「공유」
/// is pressed, as they are said — a window that answers [answer].
Future<List<String>> filesShared(
  WidgetTester tester, {
  ShareAnswer answer = ShareAnswer.opened,
}) async {
  final shared = <String>[];
  ShareSheet.debugWindow = (files, from) async {
    shared.addAll(files);
    return answer;
  };
  await tester.tap(shareButton);
  await tester.pump();
  ShareSheet.debugWindow = null;
  return shared;
}

/// [files] by their paths inside [directory], as `filesWrittenUnder` says
/// what a run wrote there.
List<String> namesUnder(Directory directory, List<String> files) => [
  for (final file in files)
    file.substring(directory.path.length + 1).replaceAll('\\', '/'),
]..sort();
