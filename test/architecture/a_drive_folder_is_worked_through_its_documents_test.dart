import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// 🗣️The Galaxy Tab (유저 2026-12-04, handing-many-outputs-to-a-drive-
/// folder-is-refused-on-android): 「셀출력 복수파일피커? 폴더피커에서
/// 구글드라이브쪽 선택할수있게됫거든? … 지금은 가능한걸 불가능하다고
/// 닫아버리고있는거같아서」. Android's folder window lists Google Drive, and a
/// folder there has no path — the app said so and closed, where the
/// provider makes and writes documents in it.
///
/// The native half: a folder with no path is handed over as the document
/// at the top of its tree, documents are made in it by name (the one
/// standing there reused, as a move into a folder replaces), and its files
/// are listed.
///
/// ⚠️A SOURCE PIN, because no machine this suite runs on is a tablet: the
/// Dart half is driven through the channel seam
/// (`a_drive_folder_is_poured_into_and_listed_test.dart`); what Drive does
/// with what it is asked is the device's to show.
void main() {
  final activity = File(
    'android/app/src/main/kotlin/com/myoun/anicel/MainActivity.kt',
  ).readAsStringSync();

  test('a picked folder with no path is handed over as the document at the '
      'top of its tree — not refused', () {
    final picked = sourceBodyOf(activity, 'private fun pickedItem(');
    expect(
      picked,
      contains('return documentItem(if (isFolder) topOfTree(uri) else uri)'),
    );
    // An expression body: no braces for `sourceBodyOf` to find — and a
    // checkout's line ends are its own, so blank space is any.
    expect(
      activity,
      matches(
        RegExp(
          r'private fun topOfTree\(tree: Uri\): Uri =\s+'
          r'DocumentsContract\.buildDocumentUriUsingTree\(\s+tree,\s+'
          r'DocumentsContract\.getTreeDocumentId\(tree\),\s+\)',
        ),
      ),
    );
  });

  test('a document is made in a folder by name — the one of its name '
      'reused, of the other kind refused — as its type', () {
    final made = sourceBodyOf(activity, 'private fun documentIn(');
    expect(made, contains('childrenOf(folder).firstOrNull { it.name == name }'));
    expect(made, contains('DocumentsContract.createDocument('));
    expect(made, contains('DocumentsContract.Document.MIME_TYPE_DIR'));
    expect(made, contains('typeOfFileNamed(name)'));
    expect(made, contains('standing.isFolder == isFolder -> standing.uri'));
    expect(made, contains('"status" to "refused"'));
  });

  test('a folder\'s files are those directly in it — a folder in it brings '
      'nothing (H93-Q1)', () {
    final listed = sourceBodyOf(activity, 'private fun documentsIn(');
    expect(listed, contains('childrenOf(folder).filter { !it.isFolder }'));
    final children = sourceBodyOf(activity, 'private fun childrenOf(');
    expect(
      children,
      contains('DocumentsContract.buildChildDocumentsUriUsingTree('),
    );
  });

  test('both are answered off the main thread — a provider may answer '
      'slowly', () {
    expect(
      activity,
      contains('answerOnMain(result, documentIn(Uri.parse(uri), name, '
          'isFolder))'),
    );
    expect(
      activity,
      contains('answerOnMain(result, documentsIn(Uri.parse(uri)))'),
    );
  });

  test('a write the provider refuses says REFUSED — the place\'s cause, '
      'not a window that did not open', () {
    final placed = sourceBodyOf(activity, 'private fun placeInDocument(');
    expect(placed, contains('"status" to "refused"'));
  });
}
