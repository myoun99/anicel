import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/services/audio/conform_pcm_codec.dart';
import 'package:anicel/src/services/audio/wav16_header.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/media/pool_file_export.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/hard_link.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/text_finders.dart';

/// 🗣️유저 2026-12-29: 「미디어풀에 있는 파일 내보내기기능도 있으면
/// 좋겠는데 … 목적은 사실 미디어풀에있는 파일 그대로 내보내기만 하면되긴해」 —
/// the pool's 내보내기 ([exportPoolFiles]). A file it writes is there, or is
/// said not to be.
void main() {
  late Directory folder;
  late String place;
  late String into;
  late List<String> offered;
  late int folders;
  late Map<String, MediaByteSource?> conforms;
  // What the project carries, by the path it came from.
  late Map<String, MediaByteSource> carried;

  String at(String name) => '${folder.path}/$name';

  MediaAsset file(
    String name, {
    String? called,
    MediaAssetKind kind = MediaAssetKind.image,
    List<int>? bytes,
  }) {
    if (bytes != null) {
      File(at(name))
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(bytes);
    }
    return MediaAsset(
      path: at(name),
      name: called ?? mediaAssetDefaultName(name),
      kind: kind,
    );
  }

  setUp(() {
    folder = Directory.systemTemp.createTempSync('anicel-pool-export');
    place = at('picked');
    into = at('out');
    Directory(into).createSync();
    offered = [];
    folders = 0;
    conforms = {};
    carried = {};
    FolderPicker.debugOperatingSystem = 'windows';
    FolderPicker.debugSaveDestinationPicker =
        ({required String suggestedName, String? initialDirectory}) async {
          offered.add(suggestedName);
          return FolderGrant.granted(path: place, kind: GrantKind.file);
        };
    FolderPicker.debugFolderPicker = ({String? initialDirectory}) async {
      folders += 1;
      return FolderGrant.granted(path: into);
    };
  });
  tearDown(() {
    FolderPicker.debugOperatingSystem = null;
    FolderPicker.debugSaveDestinationPicker = null;
    FolderPicker.debugFolderPicker = null;
    deleteTempQuietly(folder);
  });

  final reads = (
    hold: (String path) async => HeldMediaBytes(
      source: carried[path] ?? MediaFileBytes(path),
      release: () {},
      moved: const Stream<HeldBytesMove>.empty(),
      again: () => throw UnimplementedError(),
    ),
    conformNow: (String path) async => conforms[path],
  );

  void hasSound(MediaAsset asset) {
    final made = File('${asset.path}.conform')
      ..writeAsBytesSync(
        encodeConform(
          samples: Float32List(4800)..fillRange(0, 4800, 0.5),
          channels: 1,
          sampleRate: 48000,
        ),
      );
    conforms[asset.path] = MediaAppFileBytes(path: made.path, framed: false);
  }

  Future<BuildContext> pumped(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (built) {
              context = built;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    return context;
  }

  Future<void> handOver(
    WidgetTester tester,
    List<MediaAsset> files,
    PoolFileFormat format,
  ) async {
    final context = await pumped(tester);
    if (!context.mounted) {
      return;
    }
    unawaited(handPoolFilesToUser(context, files, format, reads: reads));
    await tester.pumpAndSettle();
  }

  final notice = find.text(AppText.strings.commonNotice);
  final asked = find.byKey(const ValueKey<String>('save-as-replace-dialog'));

  Future<void> answer(WidgetTester tester, {required bool replace}) async {
    await tester.tap(
      find.byKey(
        ValueKey<String>('save-as-replace-${replace ? 'confirm' : 'cancel'}'),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// [asset], carried in the project as [bytes].
  MediaAsset carry(MediaAsset asset, List<int> bytes) {
    final project = File('${asset.path}.anicel')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync([0, 0, ...bytes, 0]);
    carried[asset.path] = MediaArchiveBytes(
      archivePath: project.path,
      dataOffset: 2,
      length: bytes.length,
    );
    return asset;
  }

  testWidgets('one is asked a save window with the pool\'s name and the '
      'file\'s own extension in it, and is that file', (tester) async {
    final asset = file('Scan 1.PNG', called: 'a/key', bytes: [1, 2, 3]);
    place = at('out/key.PNG');
    await handOver(tester, [asset], PoolFileFormat.original);

    expect(offered, ['a_key.PNG']);
    expect(folders, 0);
    expect(File(place).readAsBytesSync(), [1, 2, 3]);
    expect(notice, findsNothing);
  });

  testWidgets('🚨one picked over itself is left as it is', (tester) async {
    final asset = file('one.png', bytes: [1, 2, 3]);
    place = asset.path;
    await handOver(tester, [asset], PoolFileFormat.original);

    expect(File(asset.path).readAsBytesSync(), [1, 2, 3]);
    expect(notice, findsNothing);
  });

  testWidgets('several are asked one folder, and all are in it — one lying '
      'there as it was', (tester) async {
    final lying = file('out/a.png', bytes: [7]);
    await handOver(tester, [
      file('a.png', bytes: [1]),
      lying,
      file('b.pdf', kind: MediaAssetKind.pdf, bytes: [2]),
    ], PoolFileFormat.original);

    expect(offered, isEmpty);
    expect(folders, 1);
    expect(File(at('out/a.png')).readAsBytesSync(), [7]);
    expect(File(at('out/a_2.png')).readAsBytesSync(), [1]);
    expect(File(at('out/b.pdf')).readAsBytesSync(), [2]);
    expect(Directory(into).listSync(), hasLength(3));
  });

  testWidgets('🚨what stands in the folder under the names is asked about '
      'once, by name, and nothing is written without a yes', (tester) async {
    final files = [
      file('a.png', bytes: [1]),
      file('b.png', bytes: [2]),
      file('c.png', bytes: [3]),
      // Its own place: left as it is, and not asked about.
      file('out/d.png', bytes: [4]),
    ];
    file('out/a.png', bytes: [8]);
    file('out/b.png', bytes: [9]);
    Finder says(String word) =>
        find.descendant(of: asked, matching: find.textContaining(word));

    await handOver(tester, files, PoolFileFormat.original);
    expect(asked, findsOneWidget);
    expect(says(AppText.strings.replaceFilesMessage(2)), findsOneWidget);
    expect(says('a.png'), findsOneWidget);
    expect(says('b.png'), findsOneWidget);
    expect(says('c.png'), findsNothing);
    expect(says('d.png'), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey<String>('save-as-replace-cancel')),
    );
    await tester.pumpAndSettle();
    expect(File(at('out/a.png')).readAsBytesSync(), [8]);
    expect(File(at('out/b.png')).readAsBytesSync(), [9]);
    expect(File(at('out/c.png')).existsSync(), isFalse);
    expect(notice, findsNothing);

    await handOver(tester, files, PoolFileFormat.original);
    await tester.tap(
      find.byKey(const ValueKey<String>('save-as-replace-confirm')),
    );
    await tester.pumpAndSettle();
    expect(asked, findsNothing);
    expect(File(at('out/a.png')).readAsBytesSync(), [1]);
    expect(File(at('out/b.png')).readAsBytesSync(), [2]);
    expect(File(at('out/c.png')).readAsBytesSync(), [3]);
    expect(File(at('out/d.png')).readAsBytesSync(), [4]);
  });

  group('🚨put back where it came from (card a-pool-file-is-taken-out-as-'
      'it-is, 2026-12-31): what the project carries is not the file there, '
      'which the user may have made more of since', () {
    for (final format in PoolFileFormat.values) {
      testWidgets('${format.name}: it is asked about, and is as it was where '
          'the answer is no', (tester) async {
        MediaAsset sound(String name, List<int> bytes) =>
            file(name, kind: MediaAssetKind.audio, bytes: bytes);
        final there = File(at('out/a.wav'));
        final files = [
          carry(sound('out/a.wav', [9, 9]), [1, 2]),
          sound('out/b.wav', [5]),
        ]..forEach(hasSound);

        await handOver(tester, files, format);
        expect(asked, findsOneWidget);
        expect(
          find.text(
            AppText.strings.replaceFileMessageTemplate.replaceAll(
              '{name}',
              'a.wav',
            ),
          ),
          findsOneWidget,
          reason: 'and the one read from there is not asked about',
        );
        await answer(tester, replace: false);
        expect(there.readAsBytesSync(), [9, 9]);

        await handOver(tester, files, format);
        await answer(tester, replace: true);
        switch (format) {
          case PoolFileFormat.original:
            expect(there.readAsBytesSync(), [1, 2]);
          case PoolFileFormat.wav:
            expect(readWav16Header(there.readAsBytesSync())?.dataBytes, 9600);
        }
        expect(File(at('out/b.wav')).readAsBytesSync(), [5]);
        expect(notice, findsNothing);
      });
    }

    testWidgets('nothing is asked where the file it came from is gone', (
      tester,
    ) async {
      await handOver(tester, [
        carry(file('out/a.png'), [1, 2]),
        file('b.png', bytes: [3]),
      ], PoolFileFormat.original);
      expect(asked, findsNothing);
      expect(File(at('out/a.png')).readAsBytesSync(), [1, 2]);
      expect(File(at('out/b.png')).readAsBytesSync(), [3]);
    });

    testWidgets('alone, its save window asked: it is written there', (
      tester,
    ) async {
      final asset = carry(file('one.png', bytes: [9, 9]), [1, 2]);
      place = asset.path;
      await handOver(tester, [asset], PoolFileFormat.original);
      expect(File(asset.path).readAsBytesSync(), [1, 2]);
      expect(notice, findsNothing);
    });

    testWidgets('and alone under a name typed bare, the app asks', (
      tester,
    ) async {
      final asset = carry(file('one.png', bytes: [9, 9]), [1, 2]);
      place = at('one');
      await handOver(tester, [asset], PoolFileFormat.original);
      expect(asked, findsOneWidget);
      await answer(tester, replace: false);
      expect(File(asset.path).readAsBytesSync(), [9, 9]);
    });
  });

  testWidgets('🚨the folder\'s other name is the same folder: one read from '
      'there is left, one carried is asked about', (tester) async {
    final read = file('out/a.png', bytes: [7]);
    final kept = carry(file('out/b.png', bytes: [9]), [1]);
    Link(at('aside')).createSync(into);
    into = at('aside');
    await handOver(tester, [read, kept], PoolFileFormat.original);
    expect(asked, findsOneWidget);
    expect(find.textContaining('b.png'), findsOneWidget);
    expect(find.textContaining('a.png'), findsNothing);
    await answer(tester, replace: true);
    expect(File(at('out/a.png')).readAsBytesSync(), [7]);
    expect(File(at('out/b.png')).readAsBytesSync(), [1]);
  });

  testWidgets('🚨a file that came to stand there after the question is not '
      'written over, and that one is said', (tester) async {
    file('out/a.png', bytes: [8]);
    await handOver(tester, [
      file('a.png', bytes: [1]),
      file('b.png', bytes: [2]),
    ], PoolFileFormat.original);
    expect(asked, findsOneWidget);
    file('out/b.png', bytes: [9]);
    await answer(tester, replace: true);
    expect(File(at('out/a.png')).readAsBytesSync(), [1]);
    expect(File(at('out/b.png')).readAsBytesSync(), [9]);
    expect(find.textContaining('b: '), findsOneWidget);
  });

  for (final format in PoolFileFormat.values) {
    testWidgets('🚨${format.name}: the project\'s own file, picked for what '
        'it carries, keeps all it holds', (tester) async {
      final asset = carry(
        file('line.wav', kind: MediaAssetKind.audio, bytes: [9]),
        [1, 2],
      );
      final project = File('${asset.path}.anicel');
      hasSound(asset);
      final sound = File('${asset.path}.conform').readAsBytesSync();
      project.writeAsBytesSync([0, 0, 1, 2, 0, ...sound]);
      conforms[asset.path] = MediaArchiveBytes(
        archivePath: project.path,
        dataOffset: 5,
        length: sound.length,
      );
      final held = project.readAsBytesSync();
      // Another name of it, so that no extension is put after it.
      place = hardLinked(project.path, at('project.wav'));
      await handOver(tester, [asset], format);
      expect(project.readAsBytesSync(), held);
      expect(File(place).existsSync(), isTrue);
      expect(notice, findsOneWidget);
    });
  }

  testWidgets('🚨what stood where a write failed before it began stands '
      'there still', (tester) async {
    final asset = file('line.m4a', kind: MediaAssetKind.audio, bytes: [0]);
    hasSound(asset);
    place = file('out/mine.wav', bytes: [9, 9]).path;
    FolderPicker.debugSaveDestinationPicker =
        ({required String suggestedName, String? initialDirectory}) async {
          conforms.clear();
          return FolderGrant.granted(path: place, kind: GrantKind.file);
        };
    await handOver(tester, [asset], PoolFileFormat.wav);
    expect(notice, findsOneWidget);
    expect(File(place).readAsBytesSync(), [9, 9]);
  });

  testWidgets('one taken name is asked about as a lone file\'s is, and a WAV '
      'as the file it is of', (tester) async {
    final sounds = [
      for (final name in ['a.flac', 'b.flac'])
        file(name, kind: MediaAssetKind.audio, bytes: [1]),
    ]..forEach(hasSound);
    file('out/a.wav', bytes: [8]);
    await handOver(tester, sounds, PoolFileFormat.wav);
    expect(
      find.text(
        AppText.strings.replaceFileMessageTemplate.replaceAll(
          '{name}',
          'a.wav',
        ),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('save-as-replace-cancel')),
    );
    await tester.pumpAndSettle();
    expect(File(at('out/a.wav')).readAsBytesSync(), [8]);
    expect(File(at('out/b.wav')).existsSync(), isFalse);
  });

  testWidgets('🚨one that is not there is asked no place, and is said by '
      'name beside those that came out', (tester) async {
    final gone = file('gone.png');
    await handOver(tester, [gone], PoolFileFormat.original);
    expect(offered, isEmpty);
    expect(folders, 0);
    expect(notice, findsOneWidget);
    expect(find.textContaining(gone.path), findsOneWidget);

    await handOver(tester, [
      file('a.png', bytes: [1]),
      file('b.png', bytes: [2]),
      gone,
    ], PoolFileFormat.original);
    expect(folders, 1);
    expect(Directory(into).listSync(), hasLength(2));
    expect(find.textContaining('gone: '), findsOneWidget);
  });

  testWidgets('a WAV is its sound, called as the pool calls it', (
    tester,
  ) async {
    final asset = file(
      'line.m4a',
      called: 'hero',
      kind: MediaAssetKind.audio,
      bytes: [0],
    );
    hasSound(asset);
    place = at('out/hero.wav');
    await handOver(tester, [asset], PoolFileFormat.wav);

    expect(offered, ['hero.wav']);
    expect(readWav16Header(File(place).readAsBytesSync())?.dataBytes, 9600);
    expect(notice, findsNothing);
  });

  testWidgets('🚨nor is a WAV written over the file it is of', (tester) async {
    final asset = file(
      'line.wav',
      kind: MediaAssetKind.audio,
      bytes: [1, 2, 3],
    );
    hasSound(asset);
    place = asset.path;
    await handOver(tester, [asset], PoolFileFormat.wav);

    expect(File(asset.path).readAsBytesSync(), [1, 2, 3]);
  });

  testWidgets('one with no sound asks for no place, and says so', (
    tester,
  ) async {
    final asset = file('walk.mp4', kind: MediaAssetKind.video, bytes: [0]);
    await handOver(tester, [asset], PoolFileFormat.wav);

    expect(offered, isEmpty);
    expect(find.text(AppText.strings.mediaExportWavNoAudio), findsOneWidget);
  });

  testWidgets('🚨one whose sound went while its place was picked is said, '
      'and leaves no file', (tester) async {
    final asset = file('line.m4a', kind: MediaAssetKind.audio, bytes: [0]);
    hasSound(asset);
    FolderPicker.debugSaveDestinationPicker =
        ({required String suggestedName, String? initialDirectory}) async {
          conforms.clear();
          return FolderGrant.granted(path: place, kind: GrantKind.file);
        };
    await handOver(tester, [asset], PoolFileFormat.wav);

    expect(find.text(AppText.strings.mediaExportWavUnread), findsOneWidget);
    expect(File('$place.wav').existsSync(), isFalse);
    expect(File(place).existsSync(), isFalse);
  });

  testWidgets('🚨and so is one whose place took no file', (tester) async {
    place = at('nowhere/one.png');
    await handOver(tester, [
      file('one.png', bytes: [1]),
    ], PoolFileFormat.original);

    expect(notice, findsOneWidget);
  });

  testWidgets('the window starts at 원본 그대로 and offers a WAV only where '
      'every file can have a sound', (tester) async {
    final sound = file('line.m4a', kind: MediaAssetKind.audio, bytes: [5]);
    final picture = file('one.png', bytes: [6]);

    Future<bool> offersWav(List<MediaAsset> files) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('media-export-format')),
      );
      await tester.pumpAndSettle();
      final row = tester.widget<PopupMenuItem<PanelFlyoutItem>>(
        find.byWidgetPredicate(
          (widget) =>
              widget is PopupMenuItem<PanelFlyoutItem> &&
              widget.key ==
                  const ValueKey<String>('media-export-format-wav'),
        ),
      );
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      return row.enabled;
    }

    for (final (files, said, wav) in [
      ([sound], 'line.m4a', true),
      ([sound, picture], AppText.strings.exFileCount(2), false),
    ]) {
      final context = await pumped(tester);
      if (!context.mounted) {
        return;
      }
      unawaited(exportPoolFiles(context, files, reads: reads));
      await tester.pumpAndSettle();
      expect(
        [for (final text in tester.widgetList<Text>(find.anyText())) text.data],
        containsAll([said, AppText.strings.mediaExportOriginal]),
      );
      expect(await offersWav(files), wav);
      await tester.tap(
        find.byKey(const ValueKey<String>('media-export-button')),
      );
      await tester.pumpAndSettle();
    }
    expect(offered, ['line.m4a']);
    expect(File('$place.m4a').readAsBytesSync(), [5]);
    expect(folders, 1);
  });
}
