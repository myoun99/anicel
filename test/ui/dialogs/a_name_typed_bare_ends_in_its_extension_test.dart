import 'dart:io';

import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/provider_documents.dart';
import 'package:anicel/src/ui/dialogs/folder_pick_flow.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/temp_dir.dart';

/// 🗣️H73 (유저 2026-11-24): 「갤탭에서 다른이름저장통해 png같은거 저장시
/// 확장자지우고 이름지정해서 저장하면 윈도우처럼 자동으로 확장자 안붙음.
/// 전플랫폼 통일식으로 해결」 — what a save window placed ends in the
/// extension of what was written, as a name the desktop's window answers
/// with does ([pickSaveFileForUser]): Android's save window makes the
/// document under the name typed, so the app names it.
void main() {
  late Directory temp;
  late List<(String, String)> renamed;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('anicel-bare-name');
    renamed = [];
    FolderPicker.debugDocumentRenamer = (document, name) async {
      renamed.add((document.uri, name));
      return FolderGrant.providerDocument(
        ProviderDocument(uri: '${document.uri}-renamed', name: name),
      );
    };
  });

  tearDown(() {
    FolderPicker.debugOperatingSystem = null;
    ProviderDocuments.debugReset();
    deleteTempQuietly(temp);
  });

  /// The save window placing what it was handed as [placed] — on disk too,
  /// where it is a path — and [exportFileForUser]'s answer to it.
  Future<FolderGrant?> savedAs(
    WidgetTester tester,
    FolderGrant placed, {
    String suggestedName = 'frame.png',
    Future<void> Function()? whileAsked,
  }) async {
    FolderPicker.debugFileExporter = ({
      required String sourcePath,
      String? suggestedName,
    }) async {
      if (placed.path case final path?) {
        File(sourcePath).renameSync(path);
      }
      return placed;
    };
    final source = File('${temp.path}/staged/$suggestedName')
      ..createSync(recursive: true)
      ..writeAsStringSync('picture');
    late Future<FolderGrant?> answer;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => answer = exportFileForUser(
                context,
                sourcePath: source.path,
                suggestedName: suggestedName,
                keepsSavingThere: false,
              ),
              child: const Text('save'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('save'));
    await tester.pumpAndSettle();
    await whileAsked?.call();
    return answer;
  }

  testWidgets('🚨a file placed under a name typed bare is renamed to end in '
      'its extension (Android, with All-Files access)', (tester) async {
    FolderPicker.debugOperatingSystem = 'android';
    final bare = '${temp.path}/frame';

    final saved = await savedAs(
      tester,
      FolderGrant.granted(path: bare, kind: GrantKind.file),
    );

    expect(saved?.path, '$bare.png');
    expect(File('$bare.png').readAsStringSync(), 'picture');
    expect(File(bare).existsSync(), isFalse, reason: 'moved, not copied');
  });

  testWidgets('🚨a Drive document made under a name typed bare is renamed '
      'by its provider', (tester) async {
    final saved = await savedAs(
      tester,
      const FolderGrant.providerDocument(
        ProviderDocument(uri: 'content://drive/doc/1', name: 'frame'),
      ),
    );

    expect(renamed, [('content://drive/doc/1', 'frame.png')]);
    expect(saved?.document?.name, 'frame.png');
    expect(saved?.document?.uri, 'content://drive/doc/1-renamed');
  });

  testWidgets('a name that ends in its extension is kept — whatever its '
      'case — and nothing is renamed', (tester) async {
    final typed = '${temp.path}/frame.PNG';

    final saved = await savedAs(
      tester,
      FolderGrant.granted(path: typed, kind: GrantKind.file),
    );
    final document = await savedAs(
      tester,
      const FolderGrant.providerDocument(
        ProviderDocument(uri: 'content://drive/doc/2', name: 'frame.png'),
      ),
    );

    expect(saved?.path, typed);
    expect(document?.document?.uri, 'content://drive/doc/2');
    expect(renamed, isEmpty);
  });

  testWidgets('what a sandbox grant placed stands as it is — the one file '
      'the app was handed, bookmark or none (iOS, macOS)', (tester) async {
    final bare = '${temp.path}/frame';
    for (final os in const ['ios', 'macos']) {
      FolderPicker.debugOperatingSystem = os;
      for (final bookmark in const ['b', null]) {
        final saved = await savedAs(
          tester,
          FolderGrant.granted(
            path: bare,
            bookmark: bookmark,
            kind: GrantKind.file,
          ),
        );

        expect(saved?.path, bare, reason: '$os, bookmark $bookmark');
        expect(File(bare).existsSync(), isTrue, reason: os);
      }
    }
  });

  test("the sandbox is Apple's: Android's scoped grants are not one", () {
    for (final os in const ['ios', 'macos']) {
      expect(FolderPicker.sandboxedForPlatform(os), isTrue, reason: os);
    }
    for (final os in const ['android', 'windows', 'linux']) {
      expect(FolderPicker.sandboxedForPlatform(os), isFalse, reason: os);
    }
    expect(FolderPicker.scopedForPlatform('android'), isTrue);
  });

  testWidgets('🚨a taken name is asked about, and kept when the user says '
      'no — the file stays under the name typed', (tester) async {
    final bare = '${temp.path}/frame';
    File('$bare.png').writeAsStringSync('kept');

    final saved = await savedAs(
      tester,
      FolderGrant.granted(path: bare, kind: GrantKind.file),
      whileAsked: () async {
        expect(
          find.byKey(const ValueKey<String>('save-as-replace-dialog')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('save-as-replace-cancel')),
        );
        await tester.pumpAndSettle();
      },
    );

    expect(saved?.path, bare);
    expect(File('$bare.png').readAsStringSync(), 'kept');
    expect(File(bare).readAsStringSync(), 'picture');
  });

  testWidgets('a taken name the user replaces is written over', (
    tester,
  ) async {
    final bare = '${temp.path}/frame';
    File('$bare.png').writeAsStringSync('old');

    final saved = await savedAs(
      tester,
      FolderGrant.granted(path: bare, kind: GrantKind.file),
      whileAsked: () async {
        await tester.tap(
          find.byKey(const ValueKey<String>('save-as-replace-confirm')),
        );
        await tester.pumpAndSettle();
      },
    );

    expect(saved?.path, '$bare.png');
    expect(File('$bare.png').readAsStringSync(), 'picture');
  });
}
