import 'dart:async' show FutureOr;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_coverage.dart' show TimelineBlockEdge;
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/panels/layer_cel_row.dart';
import 'package:anicel/src/ui/panels/layers_panel.dart';
import 'package:anicel/src/ui/panels/layers_panel_view.dart';
import 'package:anicel/src/ui/session/tab_rail_wiring.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show
        LayerMarkPlate,
        layerStepAbbrev,
        layerStepLabel,
        railSelectedRowColor;
import 'package:anicel/src/ui/timeline/layer_plate_words.dart'
    show RenderLabelPlate;
import 'package:anicel/src/ui/timeline/timeline_layer_controls_row.dart'
    show TimelineLayerControlsRow;

import '../../helpers/a_folder_written_around_a_row.dart';
import '../../helpers/a_session_of_painted_rows.dart' show drawingRow;
import '../../helpers/named_finders.dart';
import '../../helpers/text_finders.dart';

/// 🗣️유저 2026-12-29 (card layers-have-a-panel-of-their-own): the cut's
/// layers as a panel — 「현재헤드 모드는 … 프레임 이름까지. A2 이렇게」, 「A라는
/// 큰 셀이 젤 위에 있고, A1 A2 이렇게 클튜처럼 각 셀들 있고」, 「순서가 지금 위에
/// A1오고 아래 A6가는정렬인데, 반대로 아래에서 위로 되도록」.
void main() {
  const none = LayersPanelPictures.none;
  const now = LayersPanelView(pictures: none);
  const all = LayersPanelView(allCels: true, pictures: none);

  EditorSessionManager sessionWith(void Function(EditorSessionManager) build) {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    build(session);
    return session;
  }

  /// A drawing row with a cel on frame 0 and one on each of [frames],
  /// named 1, 2, 3 … as they come in.
  LayerId numbered(EditorSessionManager s, List<int> frames) {
    final row = drawingRow(s, frames);
    for (final (index, shown) in celsFirstShownIn(s.layerById(row)!).indexed) {
      s.activeCutControllers.timelineController.renameFrameForLayer(
        layerId: row,
        frameId: shown.cel,
        name: '${index + 1}',
      );
    }
    return row;
  }

  /// Holds [row]'s cel at [frame] over the frame after it too.
  void holdOn(EditorSessionManager s, LayerId row, int frame) =>
      s.activeCutControllers.timelineController.shiftExposureEdge(
        layerId: row,
        blockStartIndex: frame,
        edge: TimelineBlockEdge.end,
        delta: 1,
      );

  Future<ValueNotifier<LayersPanelView>> pumpPanel(
    WidgetTester tester,
    EditorSessionManager session,
    LayersPanelView view, {
    double height = 600,
  }) async {
    final shown = ValueNotifier(view);
    addTearDown(shown.dispose);
    await tester.binding.setSurfaceSize(Size(520, height));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Material(
          child: ListenableBuilder(
            listenable: Listenable.merge([
              session,
              session.railView.drawn,
              shown,
            ]),
            builder: (context, _) => LayersPanel(
              session: session,
              rail: TabRailWiring.of(session),
              view: shown.value,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return shown;
  }

  /// The name on [line]: the first of its words, its strength and its blend
  /// after it.
  Finder nameIn(Finder line) =>
      find.descendant(of: line, matching: find.anyText()).first;

  /// The words of the lines of [row] a cel's face [ofA] kind has, top to
  /// bottom.
  List<String> wordsUnder(
    WidgetTester tester,
    LayerId row, {
    required bool Function(LayerCelFace face) ofA,
  }) {
    final lines = [
      for (final element in find.byType(LayerCelRow).evaluate())
        if ((element.widget as LayerCelRow).face case final face
            when face.layer.id == row && ofA(face))
          (
            top: tester.getTopLeft(find.byWidget(element.widget)).dy,
            text: tester
                .widget<Text>(nameIn(find.byWidget(element.widget)))
                .data!,
          ),
    ]..sort((a, b) => a.top.compareTo(b.top));
    return [for (final line in lines) line.text];
  }

  /// The words of the lines of [row]'s cels, and of the layers inside them.
  List<String> celLines(WidgetTester tester, LayerId row) =>
      wordsUnder(tester, row, ofA: (face) => face.node == null);
  List<String> innerLines(WidgetTester tester, LayerId row) =>
      wordsUnder(tester, row, ofA: (face) => face.node != null);

  /// Every line in view is built: from the view's top down, one under
  /// another.
  void expectNoLineMissing(WidgetTester tester, String reason) {
    final scrolled = find.byType(Scrollable).first;
    final shown = tester.getRect(scrolled);
    final lines = [
      for (final line in [
        ...find.byType(LayerCelRow).evaluate(),
        ...find.byType(TimelineLayerControlsRow).evaluate(),
      ])
        tester.getRect(find.byWidget(line.widget)),
    ].where(shown.overlaps).toList()..sort((a, b) => a.top.compareTo(b.top));
    expect(lines, isNotEmpty, reason: reason);
    expect(lines.first.top, lessThanOrEqualTo(shown.top), reason: reason);
    for (var at = 1; at < lines.length; at += 1) {
      expect(lines[at].top, closeTo(lines[at - 1].bottom, 1), reason: reason);
    }
    if (tester.state<ScrollableState>(scrolled).position.maxScrollExtent > 0) {
      expect(
        lines.last.bottom,
        greaterThanOrEqualTo(shown.bottom - 1),
        reason: reason,
      );
    }
  }

  String nameOfRow(WidgetTester tester, LayerId row) => tester
      .widget<Text>(
        find.descendant(
          of: find.named('layers-layer-name-$row'),
          matching: find.anyText(),
        ),
      )
      .data!;

  Color? inkOf(WidgetTester tester, String text) =>
      tester.widget<Text>(find.text(text)).style?.color;

  testWidgets('a row says the cel it stands on after its name, and says the '
      'next one as the playhead moves', (tester) async {
    late LayerId row;
    final session = sessionWith((s) {
      row = numbered(s, [2, 4]);
      holdOn(s, row, 2);
    });
    await pumpPanel(tester, session, now);
    final name = session.layerById(row)!.name;

    expect(nameOfRow(tester, row), '${name}1');
    session.selectFrameIndex(3);
    await tester.pumpAndSettle();
    expect(nameOfRow(tester, row), '${name}2');
    session.selectFrameIndex(4);
    await tester.pumpAndSettle();
    expect(nameOfRow(tester, row), '${name}3');
    expect(celLines(tester, row), isEmpty);
    expect(innerLines(tester, row), ['Layer 1'], reason: 'F-758');
  });

  testWidgets('every cel stands under its layer, the first at the bottom — '
      'or at the top, turned over', (tester) async {
    late LayerId row;
    final session = sessionWith((s) => row = numbered(s, [2, 4]));
    final view = await pumpPanel(tester, session, all);
    final name = session.layerById(row)!.name;

    expect(celLines(tester, row), ['${name}3', '${name}2', '${name}1']);
    expect(nameOfRow(tester, row), name, reason: 'its cels are listed');
    expect(
      tester.getTopLeft(find.text('${name}3')).dy,
      greaterThan(tester.getTopLeft(find.named('layers-layer-name-$row')).dy),
      reason: 'the layer heads its cels',
    );

    view.value = view.value.copyWith(topDown: true);
    await tester.pumpAndSettle();
    expect(celLines(tester, row), ['${name}1', '${name}2', '${name}3']);
  });

  testWidgets('a press on a cel stands on its layer at the frame the cel '
      'first shows at, and the cel stood on is the one inked', (tester) async {
    late LayerId row;
    late LayerId other;
    final session = sessionWith((s) {
      row = numbered(s, [2, 4]);
      holdOn(s, row, 2);
      other = numbered(s, [6]);
    });
    await pumpPanel(tester, session, all);
    final name = session.layerById(row)!.name;
    expect(session.activeLayerId, other);

    await tester.tap(find.text('${name}3'));
    await tester.pumpAndSettle();
    expect(session.activeLayerId, row);
    expect(session.playheadCursors.cutFrame.value, 4);
    final accent = Theme.of(
      tester.element(find.byType(LayersPanel)),
    ).colorScheme.primary;
    expect(inkOf(tester, '${name}3'), accent);
    expect(inkOf(tester, '${name}1'), isNot(accent));

    // One line is lit, and it is of the layer in the cel: neither the cel's
    // nor its layer's row is.
    final lit = find.byWidgetPredicate(
      (widget) => switch (widget) {
        DecoratedBox(
          decoration: BoxDecoration(:final color),
          position: DecorationPosition.background,
        ) =>
          color ==
              railSelectedRowColor(
                Theme.of(tester.element(find.byType(LayersPanel))).colorScheme,
              ),
        _ => false,
      },
    );
    expect(lit, findsOneWidget);
    expect(
      find.ancestor(of: find.text('Layer 1'), matching: lit),
      findsOneWidget,
    );
    final litRow = find.named('layers-selected-layer');
    expect(litRow, findsNothing);
    await tester.tap(find.named('layers-lane-toggle-$row'));
    await tester.pumpAndSettle();
    expect(litRow, findsOneWidget, reason: 'its cels are shut: it is the line');
    await tester.tap(find.named('layers-lane-toggle-$row'));
    await tester.pumpAndSettle();

    // On a cel already shown, the playhead has nowhere to go.
    session.selectFrameIndex(3);
    await tester.pumpAndSettle();
    await tester.tap(find.text('${name}2'));
    await tester.pumpAndSettle();
    expect(session.playheadCursors.cutFrame.value, 3);
  });

  testWidgets('a layer\'s twirl shuts its cels, and opens them again', (
    tester,
  ) async {
    late LayerId row;
    final session = sessionWith((s) => row = numbered(s, [2, 4]));
    await pumpPanel(tester, session, all);
    final opensLanes = session.railView.expandedLaneLayerIds.value;

    await tester.tap(find.named('layers-lane-toggle-$row'));
    await tester.pumpAndSettle();
    expect(celLines(tester, row), isEmpty);
    expect(innerLines(tester, row), isEmpty);
    expect(
      session.railView.expandedLaneLayerIds.value,
      opensLanes,
      reason: 'the timeline\'s lanes are not what it turned',
    );

    await tester.tap(find.named('layers-lane-toggle-$row'));
    await tester.pumpAndSettle();
    expect(celLines(tester, row), hasLength(3));
  });

  testWidgets('a row carried over another lands past it, the cels between '
      'them no rows', (tester) async {
    late LayerId lowest;
    late LayerId under;
    late LayerId over;
    final session = sessionWith((s) {
      lowest = numbered(s, [2, 4]);
      under = numbered(s, [2, 4]);
      over = numbered(s, [2, 4]);
    });
    await pumpPanel(tester, session, all, height: 900);
    List<LayerId> theThree() => [
      for (final layer in session.layers)
        if ([lowest, under, over].contains(layer.id)) layer.id,
    ];
    expect(theThree(), [lowest, under, over]);
    // A row in the selection is carried; one outside it is selected.
    session.rowSelection.value = [LayerRowAddress(over)];
    await tester.pumpAndSettle();

    Offset at(LayerId row) =>
        tester.getCenter(find.named('layers-layer-name-$row'));
    final gesture = await tester.startGesture(
      at(over),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, 26));
    await tester.pump();
    await gesture.moveTo(at(under) + const Offset(0, 10));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(theThree(), [lowest, over, under]);
  });

  testWidgets('of a layer of hundreds of cels only those in view are built, '
      'and the one stood on is brought there', (tester) async {
    late LayerId row;
    final session = sessionWith(
      (s) => row = numbered(s, [for (var at = 1; at < 200; at += 1) at]),
    );
    await pumpPanel(tester, session, all, height: 400);
    final name = session.layerById(row)!.name;
    final built = find.byType(LayerCelRow).evaluate().length;
    expect(built, inInclusiveRange(1, 40));

    session.selectFrameIndex(99);
    await tester.pumpAndSettle();
    expect(find.text('${name}100').hitTestable(), findsOneWidget);
    expect(find.byType(LayerCelRow).evaluate().length, lessThan(41));

    // And as the panel opens.
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpPanel(tester, session, all, height: 400);
    expect(find.text('${name}100').hitTestable(), findsOneWidget);
  });

  testWidgets('🚨the list scrolled to its end shows its lines whatever makes '
      'them fewer or lower', (tester) async {
    const large = LayersPanelPictures.large;
    const medium = LayersPanelPictures.medium;
    const listed = LayersPanelView(allCels: true, pictures: none);
    List<LayerId> twentyRows(EditorSessionManager s) => [
      for (var row = 0; row < 20; row += 1) drawingRow(s, const []),
    ];
    // A list too long for its view: what is in it, how it is viewed, and
    // what then takes from it.
    final cases =
        <
          String,
          (
            LayersPanelView,
            FutureOr<void> Function(ValueNotifier<LayersPanelView>) Function(
              EditorSessionManager,
            ),
          )
        >{
          for (final (from, to) in [
            (large, none),
            (medium, none),
            (large, medium),
          ])
            '${from.name} pictures made ${to.name}': (
              LayersPanelView(allCels: true, pictures: from),
              (s) {
                numbered(s, [2, 4, 6, 8, 10]);
                return (view) => view.value = LayersPanelView(
                  allCels: true,
                  pictures: to,
                );
              },
            ),
          'a cut of fewer rows stood in': (
            now,
            (s) {
              final short = s.activeCutId!;
              s.cutVerbs.createCut();
              twentyRows(s);
              return (_) => s.selectCut(short);
            },
          ),
          'rows deleted': (
            now,
            (s) {
              final rows = twentyRows(s);
              return (_) => s.layerVerbs.deleteLayers(rows, step: 'delete');
            },
          ),
          'a folder shut': (
            now,
            (s) {
              const folder = LayerId('folder');
              final cut = s.activeCutId!;
              final rows = twentyRows(s);
              writeAFolderAround(
                s.repository,
                cutId: cut,
                member: rows.last,
                folderId: folder,
              );
              for (final row in rows) {
                s.repository.updateLayerFolderId(
                  cutId: cut,
                  layerId: row,
                  folderId: folder,
                );
              }
              return (_) => s.folders.toggleLayerCollapsed(folder);
            },
          ),
          'the cels of a layer shut': (
            listed,
            (s) {
              // The lower of the two, so its own row is in view at the end.
              final row = numbered(s, [2, 4, 6]);
              numbered(s, [for (var at = 1; at < 20; at += 1) at]);
              return (_) => tester.tap(find.named('layers-lane-toggle-$row'));
            },
          ),
          'the cels listed no more': (
            listed,
            (s) {
              numbered(s, [for (var at = 1; at < 20; at += 1) at]);
              return (view) => view.value = now;
            },
          ),
        };
    for (final MapEntry(key: reason, value: (from, build)) in cases.entries) {
      late FutureOr<void> Function(ValueNotifier<LayersPanelView>) lessen;
      final session = sessionWith((s) => lessen = build(s));
      final view = await pumpPanel(tester, session, from, height: 420);
      final list = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      final before = list.maxScrollExtent;
      expect(before, greaterThan(0), reason: 'premise: $reason');
      list.jumpTo(before);
      await tester.pumpAndSettle();

      await lessen(view);
      await tester.pumpAndSettle();
      expect(
        list.maxScrollExtent,
        lessThan(before),
        reason: 'premise: $reason',
      );
      expectNoLineMissing(tester, reason);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('a row of one picture lists no cels', (tester) async {
    late Layer image;
    final session = sessionWith((s) {
      s.layerStack.addLayerOfKind(LayerKind.image);
      image = s.activeLayer!;
    });
    expect(image.kind.holdsSingleCel, isTrue);
    final view = await pumpPanel(tester, session, now);
    final said = nameOfRow(tester, image.id);
    view.value = all;
    await tester.pumpAndSettle();
    expect(celLines(tester, image.id), isEmpty);
    expect(innerLines(tester, image.id), ['Layer 1'], reason: 'F-758');
    expect(
      nameOfRow(tester, image.id),
      said,
      reason: 'its row is where its cel is said, listed or not',
    );
  });

  testWidgets('with no pictures the rows stand as tall as the timeline\'s; '
      'bigger ones make them taller', (tester) async {
    late LayerId row;
    final session = sessionWith((s) => row = numbered(s, [2]));
    final view = await pumpPanel(tester, session, now);
    double rowPitch() {
      final names = [
        for (final layer in session.layers)
          if (find.named('layers-layer-name-${layer.id}').evaluate().isNotEmpty)
            tester.getCenter(find.named('layers-layer-name-${layer.id}')).dy,
      ]..sort();
      return names[1] - names[0];
    }

    expect(rowPitch(), 28);
    expect(find.named('layers-layer-blend-$row'), findsOneWidget);
    view.value = const LayersPanelView();
    await tester.pumpAndSettle();
    expect(rowPitch(), greaterThan(LayersPanelPictures.medium.height));
    view.value = const LayersPanelView(pictures: LayersPanelPictures.large);
    await tester.pumpAndSettle();
    expect(rowPitch(), greaterThan(LayersPanelPictures.large.height));
  });

  testWidgets('🚨beside the largest pictures a row stands on two lines: the '
      'blend column\'s on the lower, all else on the upper — an S row\'s '
      'volume and the camera\'s path with it (-Q11)', (tester) async {
    late LayerId row;
    final session = sessionWith((s) => row = numbered(s, [2]));
    final view = await pumpPanel(tester, session, now, height: 1400);
    LayerId rowOf(bool Function(LayerKind kind) isIt) =>
        session.layers.firstWhere((layer) => isIt(layer.kind)).id;
    final sound = rowOf((kind) => kind == LayerKind.se);
    final camera = rowOf((kind) => kind.carriesCameraPath);
    Rect at(String name) => tester.getRect(find.named('layers-$name'));
    // What a row holds in the blend column, and what else it holds.
    final held = {
      row: ('layer-blend-$row', ['visibility', 'timesheet', 'fx']),
      sound: ('layer-mute-$sound', ['visibility', 'timesheet', 'fx']),
      camera: ('layer-camera-path-$camera', ['visibility', 'timesheet', 'fx']),
    };
    for (final MapEntry(key: id, value: (blend, others)) in held.entries) {
      for (final other in others) {
        expect(
          at(blend).center.dy,
          closeTo(at('layer-$other-$id').center.dy, 1),
          reason: 'premise: $other of $id on one line with $blend',
        );
      }
    }
    final ends = at('layer-blend-$row').right;

    view.value = const LayersPanelView(pictures: LayersPanelPictures.large);
    await tester.pumpAndSettle();
    for (final MapEntry(key: id, value: (blend, others)) in held.entries) {
      final whole = at('layer-row-$id');
      for (final other in others) {
        final rect = at('layer-$other-$id');
        expect(rect.bottom, lessThanOrEqualTo(whole.center.dy + 1));
        expect(
          rect.center.dy,
          closeTo(at('layer-name-$id').center.dy, 1),
          reason: '$other of $id stands by the name',
        );
      }
      expect(at(blend).top, greaterThanOrEqualTo(whole.center.dy - 1));
      expect(at(blend).bottom, lessThanOrEqualTo(whole.bottom));
      expect(whole.height, at('layer-row-$row').height);
    }
    expect(at('layer-blend-$row').right, ends);
    final label = at('layer-mark-$row');
    expect(
      label.height,
      closeTo(at('layer-row-$row').height, 2),
      reason: 'the label is the whole row tall',
    );
  });

  testWidgets('beside the largest pictures a cel\'s name stands on its row\'s '
      'upper line, as the layers\' do', (tester) async {
    late LayerId row;
    final session = sessionWith((s) => row = numbered(s, [2, 4]));
    final view = await pumpPanel(tester, session, all, height: 1400);
    final cel = find.byType(LayerCelRow).first;
    double nameAt() =>
        tester.getCenter(nameIn(cel)).dy - tester.getRect(cel).top;

    expect(nameAt(), closeTo(tester.getSize(cel).height / 2, 1));
    view.value = const LayersPanelView(
      allCels: true,
      pictures: LayersPanelPictures.large,
    );
    await tester.pumpAndSettle();
    expect(
      nameAt(),
      closeTo(
        tester.getCenter(find.named('layers-layer-name-$row')).dy -
            tester.getRect(find.named('layers-layer-row-$row')).top,
        1.5,
      ),
    );
  });

  testWidgets('a row as tall as its picture writes its label\'s name out, one '
      'on the timeline\'s line its short name (I-187-Q9)', (tester) async {
    const process = LayerProcess.layout;
    expect(
      layerStepLabel(process),
      isNot(layerStepAbbrev(process)),
      reason: 'premise: the name and its short form differ',
    );
    late LayerId row;
    final session = sessionWith((s) => row = numbered(s, [2]));
    expect(
      session.layerById(row)!.mark.process,
      process,
      reason: 'premise: a drawing row starts as a layout',
    );
    final view = await pumpPanel(tester, session, now);
    List<String> written() => [
      for (final word
          in tester
              .renderObject<RenderLabelPlate>(
                find.descendant(
                  of: find.named('layers-layer-mark-$row'),
                  matching: find.byType(LayerMarkPlate),
                ),
              )
              .words)
        word.text,
    ];

    expect(written(), [layerStepAbbrev(process)]);
    for (final pictures in [
      LayersPanelPictures.medium,
      LayersPanelPictures.large,
    ]) {
      view.value = LayersPanelView(pictures: pictures);
      await tester.pumpAndSettle();
      expect(written(), [layerStepLabel(process)], reason: '$pictures');
    }
  });

  test('the view a file keeps is the view it was', () {
    const view = LayersPanelView(
      allCels: true,
      topDown: true,
      pictures: LayersPanelPictures.large,
    );
    expect(LayersPanelView.fromJson(view.toJson()), view);
    expect(LayersPanelView.fromJson(null), const LayersPanelView());
    expect(
      LayersPanelView.fromJson({'pictures': 'of another build'}),
      const LayersPanelView(),
    );
  });
}
