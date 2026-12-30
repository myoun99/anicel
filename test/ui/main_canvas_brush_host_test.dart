import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/main_canvas_brush_host.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';

import '../helpers/brush_canvas_fixture.dart';

/// Whether the canvas's one editing view takes a stroke.
bool editable(WidgetTester tester) => tester
    .widget<InteractiveBrushEditCanvasView>(
      find.byType(InteractiveBrushEditCanvasView),
    )
    .editable;

void main() {
  testWidgets('with no cel stood on, the editing view is there and stands '
      'down — and its stack and the door of its edits are handed up as the '
      'canvas is built', (tester) async {
    final stacks = <BrushFrameEditingCoordinator>[];
    final doors = <bool Function(Iterable<BrushFrameKey> cels)>[];
    Future<void> build({BrushFrameKey? on}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MainCanvasBrushHost(
              activeFrameKey: on,
              onCoordinatorMade: stacks.add,
              onEditDoor: doors.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await build();
    expect(find.byType(BrushCanvasPanel), findsOneWidget);
    expect(editable(tester), isFalse, reason: 'drawing needs a cel');
    expect((stacks.length, doors.length), (1, 1));
    final stack = stacks.single;
    expect(
      stack.frameStore.frameOrNull(stack.activeFrameKey),
      isNull,
      reason: 'no cel is made for it to stand on',
    );

    const key = BrushFrameKey(
      projectId: ProjectId('project-real'),
      trackId: TrackId('track-real'),
      cutId: CutId('cut-real'),
      layerId: LayerId('layer-real'),
      pictureId: PictureId.first(FrameId('frame-real')),
    );
    await build(on: key);
    expect(editable(tester), isTrue);
    expect(stack.activeFrameKey, key);

    await build();
    expect(editable(tester), isFalse);
    expect(
      (stacks.length, doors.length),
      (1, 1),
      reason: 'one stack for as long as the canvas is there',
    );
  });

  testWidgets('missing selection does not create fake editable brush state', (
    tester,
  ) async {
    const key = BrushFrameKey(
      projectId: ProjectId('project-real'),
      trackId: TrackId('track-real'),
      cutId: CutId('cut-real'),
      layerId: LayerId('layer-real'),
      pictureId: PictureId.first(FrameId('frame-real')),
    );

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: MainCanvasBrushHost())),
    );
    await tester.pumpAndSettle();
    expect(editable(tester), isFalse);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: MainCanvasBrushHost(activeFrameKey: key)),
      ),
    );
    await tester.pumpAndSettle();

    // R13-2: the view's key is STABLE ('brush-canvas-view'); the edited cel
    // is the widget's frameId, not the key.
    final view = tester.widget<InteractiveBrushEditCanvasView>(
      find.byType(InteractiveBrushEditCanvasView),
    );
    expect(view.pictureId.cel, const FrameId('frame-real'));
    expect(view.editable, isTrue);
  });

  testWidgets(
    'explicit fixture data injection embeds reusable brush view without screen',
    (tester) async {
      final frameKeys = BrushCanvasFixture.createFrameKeys();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MainCanvasBrushHost(
              activeFrameKey: frameKeys.first,
              availableFrameKeys: frameKeys,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('main-canvas-brush-host')),
        findsOneWidget,
      );
      expect(find.byType(BrushCanvasPanel), findsOneWidget);
      expect(find.byType(InteractiveBrushEditCanvasView), findsOneWidget);
      expect(
        tester
            .widget<InteractiveBrushEditCanvasView>(
              find.byType(InteractiveBrushEditCanvasView),
            )
            .pictureId.cel,
        frameKeys.first.pictureId.cel,
      );
      expect(
        find.byKey(const ValueKey<String>('brush-frame-1-button')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('brush-frame-2-button')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('brush-frame-3-button')),
        findsNothing,
      );
      expect(find.text('Debug Reset Session'), findsNothing);
      expect(find.text('Black'), findsNothing);
      expect(find.text('Red'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('brush-workspace-screen')),
        findsNothing,
      );
    },
  );

  testWidgets('accepts a supplied non-fixture active frame key', (
    tester,
  ) async {
    const key = BrushFrameKey(
      projectId: ProjectId('project-real'),
      trackId: TrackId('track-real'),
      cutId: CutId('cut-real'),
      layerId: LayerId('layer-real'),
      pictureId: PictureId.first(FrameId('frame-real')),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: MainCanvasBrushHost(activeFrameKey: key)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(InteractiveBrushEditCanvasView), findsOneWidget);
    expect(
      tester
          .widget<InteractiveBrushEditCanvasView>(
            find.byType(InteractiveBrushEditCanvasView),
          )
          .pictureId.cel,
      const FrameId('frame-real'),
    );
  });

  testWidgets('recreates sessions when active cut canvas size changes', (
    tester,
  ) async {
    const key = BrushFrameKey(
      projectId: ProjectId('project-real'),
      trackId: TrackId('track-real'),
      cutId: CutId('cut-real'),
      layerId: LayerId('layer-real'),
      pictureId: PictureId.first(FrameId('frame-real')),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MainCanvasBrushHost(
            activeFrameKey: key,
            canvasSize: CanvasSize(width: 64, height: 48),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    var view = tester.widget<InteractiveBrushEditCanvasView>(
      find.byType(InteractiveBrushEditCanvasView),
    );
    expect(
      view.celNow().canvasSize,
      const CanvasSize(width: 64, height: 48),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MainCanvasBrushHost(
            activeFrameKey: key,
            canvasSize: CanvasSize(width: 96, height: 72),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    view = tester.widget<InteractiveBrushEditCanvasView>(
      find.byType(InteractiveBrushEditCanvasView),
    );
    expect(
      view.celNow().canvasSize,
      const CanvasSize(width: 96, height: 72),
    );
  });

  testWidgets('updates canvas when active frame key changes', (tester) async {
    const frameA = BrushFrameKey(
      projectId: ProjectId('project-real'),
      trackId: TrackId('track-real'),
      cutId: CutId('cut-real'),
      layerId: LayerId('layer-real'),
      pictureId: PictureId.first(FrameId('frame-a')),
    );
    const frameB = BrushFrameKey(
      projectId: ProjectId('project-real'),
      trackId: TrackId('track-real'),
      cutId: CutId('cut-real'),
      layerId: LayerId('layer-real'),
      pictureId: PictureId.first(FrameId('frame-b')),
    );
    const frames = [frameA, frameB];

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MainCanvasBrushHost(
            activeFrameKey: frameA,
            availableFrameKeys: frames,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    InteractiveBrushEditCanvasView view() =>
        tester.widget<InteractiveBrushEditCanvasView>(
          find.byType(InteractiveBrushEditCanvasView),
        );
    expect(view().pictureId.cel, const FrameId('frame-a'));
    final elementBefore = tester.element(
      find.byType(InteractiveBrushEditCanvasView),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MainCanvasBrushHost(
            activeFrameKey: frameB,
            availableFrameKeys: frames,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(view().pictureId.cel, const FrameId('frame-b'));
    // R13-2: the stable key keeps the ELEMENT alive across cel flips — the
    // view resets in place instead of remounting (the flip hitch).
    expect(
      identical(
        tester.element(find.byType(InteractiveBrushEditCanvasView)),
        elementBefore,
      ),
      isTrue,
      reason: 'cel changes must not remount the interactive view',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MainCanvasBrushHost(
            activeFrameKey: frameA,
            availableFrameKeys: frames,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(view().pictureId.cel, const FrameId('frame-a'));
  });
}
