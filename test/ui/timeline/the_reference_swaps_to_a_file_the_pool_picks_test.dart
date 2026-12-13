// 🗣️I-222 (유저 2026-12-13): the reference popover's 「참조 대상 바꾸기」 —
// 「기존에 드래그드롭으로 참조변경하는 기능 있으니 통일할거 통일」, and -Q1
// 「풀 보기를 담은 작은 창」: the window holds the pool's own view, the files
// the rows cannot take dim, and the file picked there is what a file let
// go on the row would be — the same swap, behind the same wait window, as
// ONE undo step.
import 'dart:io';

import 'package:flutter/gestures.dart' show kDoubleTapMinTime;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/services/import/media_import_planner.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/media/media_pool_chooser.dart';
import 'package:anicel/src/ui/media/media_pool_panel.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/media/media_pool_view.dart';
import 'package:anicel/src/ui/timeline/layer_reference_popover.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/app_window.dart';

import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-reference-swap');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  group('the popover\'s 「참조 대상 바꾸기」', () {
    /// A session with one linked reference row per file, by file name.
    Future<(EditorSessionManager, Map<String, LayerId>)> sessionWith(
      WidgetTester tester,
      List<String> files,
    ) async {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      final rows = <String, LayerId>{};
      await tester.runAsync(() async {
        for (final name in files) {
          await s.importDoors.importImageFile(
            path: await writeSolidPng(tempDir, name),
            destination: ImportDestination.activeCutLayer,
            copyIntoProject: false,
          );
          rows[name] = s.requireActiveCut.layers
              .firstWhere(
                (layer) =>
                    layer.mediaReference != null &&
                    !rows.containsValue(layer.id),
              )
              .id;
        }
      });
      return (s, rows);
    }

    Layer current(EditorSessionManager s, LayerId id) =>
        s.requireActiveCut.layers.firstWhere((layer) => layer.id == id);

    String pathOf(EditorSessionManager s, String name) => s
        .mediaPool
        .mediaAssets
        .firstWhere((asset) => asset.path.endsWith(name))
        .path;

    Future<void> openOn(
      WidgetTester tester,
      EditorSessionManager s,
      LayerId pressed, {
      MediaFileChooser? chooseFile,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showLayerReferencePopover(
                  context,
                  session: s,
                  layerId: pressed,
                  chooseFile: chooseFile,
                ),
                child: const Text('file button'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('file button'));
      await tester.pumpAndSettle();
    }

    AppIconButton swap(WidgetTester tester) => tester.widget<AppIconButton>(
      find.byWidgetPredicate(
        (widget) =>
            widget is AppIconButton &&
            widget.keyValue == 'layer-reference-swap',
      ),
    );

    testWidgets('the file the window picks is the row\'s now — the drop\'s '
        'own swap, behind the wait window, ONE undo; the window is asked '
        'what the row takes', (tester) async {
      final (s, rows) = await sessionWith(tester, [
        'bg_street.png',
        'bg_night.png',
      ]);
      final street = rows['bg_street.png']!;
      final night = pathOf(s, 'bg_night.png');
      final before = current(s, street);
      bool Function(String path)? asked;
      await openOn(
        tester,
        s,
        street,
        chooseFile: (context, takes) async {
          asked = takes;
          return night;
        },
      );
      final steps = s.historyManager.undoCount;

      await tester.tap(
        find.byKey(const ValueKey<String>('layer-reference-swap')),
      );
      await tester.pump();
      await settleAsync(
        tester,
        () =>
            find
                .byKey(const ValueKey<String>('reference-swap-progress'))
                .evaluate()
                .isEmpty &&
            current(s, street).mediaReference!.assetPath == night,
      );

      expect(asked?.call(night), isTrue);
      expect(
        asked?.call(before.mediaReference!.assetPath),
        isFalse,
        reason: 'the file it shows already',
      );
      expect(asked?.call('C:/snd/clap.wav'), isFalse, reason: 'no still');
      expect(current(s, street).mediaReference!.assetPath, night);
      expect(
        current(s, street).mediaReference!.fx,
        before.mediaReference!.fx,
        reason: 'the row keeps every answer it gave (I-47)',
      );
      expect(s.historyManager.undoCount, steps + 1);
      s.historyManager.undo();
      expect(current(s, street), before);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('pressed INSIDE the selection, every selected row takes the '
        'file — ONE undo for all', (tester) async {
      final (s, rows) = await sessionWith(tester, [
        'bg_street.png',
        'bg_night.png',
        'bg_dawn.png',
      ]);
      final street = rows['bg_street.png']!;
      final night = rows['bg_night.png']!;
      final dawn = pathOf(s, 'bg_dawn.png');
      s.rowSelection.value = [
        LayerRowAddress(street),
        LayerRowAddress(night),
      ];
      await openOn(
        tester,
        s,
        street,
        chooseFile: (context, takes) async => dawn,
      );
      final steps = s.historyManager.undoCount;

      await tester.tap(
        find.byKey(const ValueKey<String>('layer-reference-swap')),
      );
      await tester.pump();
      await settleAsync(
        tester,
        () =>
            find
                .byKey(const ValueKey<String>('reference-swap-progress'))
                .evaluate()
                .isEmpty &&
            current(s, street).mediaReference!.assetPath == dawn &&
            current(s, night).mediaReference!.assetPath == dawn,
      );
      await tester.pump();

      expect(current(s, street).mediaReference!.assetPath, dawn);
      expect(current(s, night).mediaReference!.assetPath, dawn);
      expect(s.historyManager.undoCount, steps + 1);
      s.historyManager.undo();
      expect(current(s, street).mediaReference!.assetPath, isNot(dawn));
      expect(current(s, night).mediaReference!.assetPath, isNot(dawn));
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('dark where the host has no pool to show, or the pool has no '
        'file the rows would take', (tester) async {
      final (s, rows) = await sessionWith(tester, ['bg_street.png']);
      await openOn(tester, s, rows['bg_street.png']!);
      expect(swap(tester).onPressed, isNull, reason: 'no chooser');

      await tester.pumpWidget(const SizedBox.shrink());
      await openOn(
        tester,
        s,
        rows['bg_street.png']!,
        chooseFile: (context, takes) async => null,
      );
      expect(
        swap(tester).onPressed,
        isNull,
        reason: 'the pool holds only the file the row shows',
      );
    });
  });

  group('the window holding the pool\'s view', () {
    final a = MediaAsset(path: 'C:/m/a.png', name: 'a');
    final b = MediaAsset(path: 'C:/m/b.png', name: 'b');
    final clap = MediaAsset(path: 'C:/m/clap.wav', name: 'clap');

    /// Opens the window over a pool of [a], [b] and [clap], taking the two
    /// stills — and answers what it hands back.
    Future<String? Function()> open(WidgetTester tester) async {
      String? answer;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () async {
                  answer = await showMediaPoolChooser(
                    context,
                    MediaPoolChooser(
                      title: 'swap',
                      standing: const MediaPoolView(),
                      takes: (path) => path != clap.path,
                      pool: (picks, view, onChoose) =>
                          ValueListenableBuilder<MediaPoolView>(
                            valueListenable: view,
                            builder: (context, shown, _) => MediaPoolPanel(
                              assets: [a, b, clap],
                              picks: picks,
                              usesOf: (_) => const [],
                              onRenameAsset: (_, _) {},
                              onRelinkAsset: (_, _, _) {},
                              onRemoveAsset: (_) {},
                              onPromoteAsset: (_) async => false,
                              onExportAssetWav: (_) async => false,
                              view: shown,
                              onView: (next) => view.value = next,
                              takes: (path) => path != clap.path,
                              onChoose: onChoose,
                            ),
                          ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return () => answer;
    }

    VoidCallback? choose(WidgetTester tester) => tester
        .widget<AppWindowActionButton>(
          find.byWidgetPredicate(
            (widget) =>
                widget is AppWindowActionButton &&
                widget.action.actionKey ==
                    const ValueKey<String>('media-pool-chooser-choose'),
          ),
        )
        .action
        .onPressed;

    /// How dim [name] stands: the opacities over it, multiplied.
    double shown(WidgetTester tester, String name) => find
        .ancestor(of: find.text(name), matching: find.byType(Opacity))
        .evaluate()
        .fold<double>(
          1,
          (shown, element) => shown * (element.widget as Opacity).opacity,
        );

    testWidgets('a file the rows cannot take is dim, and is not chosen; '
        '「바꾸기」 answers the one file picked', (tester) async {
      final answer = await open(tester);
      expect(shown(tester, 'clap'), 0.4, reason: 'dim once, name and all');
      expect(shown(tester, 'a'), 1);
      expect(choose(tester), isNull, reason: 'nothing picked');

      await tester.tap(find.text('clap'));
      await tester.pumpAndSettle();
      expect(choose(tester), isNull, reason: 'picked, and not taken');

      await tester.tap(find.text('a'));
      await tester.pumpAndSettle();
      expect(choose(tester), isNotNull);
      // As a hand presses it: down, a frame, up — a press the pool took for
      // one outside it would have let the pick go on the down.
      final press = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey<String>('media-pool-chooser-choose')),
        ),
      );
      await tester.pump();
      await press.up();
      await tester.pumpAndSettle();
      expect(answer(), a.path);
    });

    testWidgets('a double click answers a file taken, and does nothing on '
        'one that is not', (tester) async {
      final answer = await open(tester);
      await tester.tap(find.text('clap'));
      await tester.pump(kDoubleTapMinTime);
      await tester.tap(find.text('clap'));
      await tester.pumpAndSettle();
      expect(find.byType(MediaPoolChooser), findsOneWidget);

      await tester.tap(find.text('b'));
      await tester.pump(kDoubleTapMinTime);
      await tester.tap(find.text('b'));
      await tester.pumpAndSettle();
      expect(find.byType(MediaPoolChooser), findsNothing);
      expect(answer(), b.path);
    });

    testWidgets('cancel answers nothing, and the window\'s picks are its '
        'own', (tester) async {
      final answer = await open(tester);
      await tester.tap(find.text('a'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('media-pool-chooser-cancel')),
      );
      await tester.pumpAndSettle();
      expect(answer(), isNull);
    });
  });
}
