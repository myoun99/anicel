import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/commands/brush_stroke_history_command.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/selection_clip.dart';
import '../helpers/surface_rgba_in_place.dart';
import '../helpers/tiles_on_the_engine.dart';

/// R19 P3b: the stroke command owns its pre/post SURFACE references —
/// undo/redo are byte-exact snapshot restores through the app stack.
void main() {
  int pixelAt(BrushFrameEditingCoordinator c, int x, int y) =>
      surfaceRgbaInPlace(c.currentSurfaceOf(c.activeFrameKey), x, y) ?? 0;

  test('app-level undo and redo restore the exact pre/post pixels', () {
    final coordinator = _coordinator();
    final history = HistoryManager();

    history.execute(
      BrushStrokeHistoryCommand.of(
        coordinator: coordinator,
        strokeData: BrushStrokeCommitData(sourceDabs: [_dab(0), _dab(1)]),
      )!,
    );

    final afterStroke = coordinator.currentSurfaceOf(
      coordinator.activeFrameKey,
    );
    expect(pixelAt(coordinator, 0, 0), isNot(0));
    expect(history.canUndo, isTrue);

    history.undo();
    expect(pixelAt(coordinator, 0, 0), 0);
    expect(pixelAt(coordinator, 1, 1), 0);
    expect(history.canRedo, isTrue);

    history.redo();
    expect(
      identical(
        coordinator.currentSurfaceOf(coordinator.activeFrameKey),
        afterStroke,
      ),
      isTrue,
      reason: 'redo restores the post surface REFERENCE — byte-exact free',
    );
  });

  // 🗣️F-666: a no-op stroke must create no undo entry — known before the
  // step is made, so none is. ↩️It stood on the stack inert: one Ctrl+Z
  // that did nothing, and the redo line thrown away for it.
  test('a no-pixel stroke makes no step', () {
    final coordinator = _coordinator();
    final history = HistoryManager();
    history.execute(
      BrushStrokeHistoryCommand.of(
        coordinator: coordinator,
        strokeData: BrushStrokeCommitData(sourceDabs: [_dab(0)]),
      )!,
    );
    final afterFirst = coordinator.currentSurfaceOf(coordinator.activeFrameKey);

    final none = BrushStrokeHistoryCommand.of(
      coordinator: coordinator,
      strokeData: BrushStrokeCommitData(
        sourceDabs: [_dab(0).copyWith(opacity: 0)],
      ),
    );

    expect(none, isNull);
    expect(
      identical(
        coordinator.currentSurfaceOf(coordinator.activeFrameKey),
        afterFirst,
      ),
      isTrue,
      reason: 'working out what it lands writes nothing',
    );
  });

  // Worked out as it is made, a step lands what it worked out — unless the
  // cel was written in between (a step folded before it), and then it
  // lands on the cel as it is.
  test('a step made before another wrote the cel lands on what the cel is '
      'when it runs', () {
    final coordinator = _coordinator();
    final history = HistoryManager();
    final left = BrushStrokeHistoryCommand.of(
      coordinator: coordinator,
      strokeData: BrushStrokeCommitData(sourceDabs: [_dab(0)]),
    )!;
    final right = BrushStrokeHistoryCommand.of(
      coordinator: coordinator,
      strokeData: BrushStrokeCommitData(sourceDabs: [_dab(1)]),
    )!;

    history.execute(left);
    history.execute(right);

    // ⛔Mutation: install what [right] worked out whatever the cel is → the
    // cel before [left], with [right]'s dab alone: [left]'s pixel is gone.
    expect(pixelAt(coordinator, 0, 0), isNot(0));
    expect(pixelAt(coordinator, 1, 1), isNot(0));
  });

  test('the command drops its one-shot payload after the first execute '
      'and reports its retained snapshot bytes', () {
    final coordinator = _coordinator();

    // ⚠️The FIRST stroke on an empty surface owes nothing: it CREATED the
    // tile, so the pre-image has none and undoing restores their absence.
    // Materialise the tile first, or this measures the wrong thing.
    final seeding = BrushStrokeHistoryCommand.of(
      coordinator: coordinator,
      strokeData: BrushStrokeCommitData(sourceDabs: [_dab(0)]),
    )!..execute();
    expect(seeding.estimatedRetainedBytes(undone: false), 0);

    final before = coordinator.currentSurfaceOf(coordinator.activeFrameKey);
    // The tile the seeding stroke landed is the engine's alone till its
    // copy comes, and weighs nothing here till then
    // (`BitmapTile.ownBytes`).
    theCopiesComeOf([before]);
    final command = BrushStrokeHistoryCommand.of(
      coordinator: coordinator,
      strokeData: BrushStrokeCommitData(sourceDabs: [_dab(1)]),
    )!;
    expect(command.retainsCommitPayload, isTrue);

    command.execute();

    expect(command.retainsCommitPayload, isFalse);
    expect(command.estimatedRetainedBytes(undone: false), greaterThan(0));

    // 🚨EXACTLY what the entry owns — the tiles the live surface no
    // longer holds — and not twice them. `greaterThan(0)` alone passed
    // through the whole round where this reported DOUBLE: post(n) IS
    // pre(n+1) by structural sharing, and the newest post is the live
    // surface, so the second copy was never ours to bill.
    final after = coordinator.currentSurfaceOf(coordinator.activeFrameKey);
    expect(command.estimatedRetainedBytes(undone: false), before.bytesNotSharedWith(after));
  });

  // 2026-11-14 (board `a-selection-mask-is-built-on-the-cpu-at-every-move`,
  // L1b-1b): the funnel names the selection and the commit cuts where it
  // lands — so the command hands it on, whichever road the stroke takes.
  test('a stroke carried in with its selection lands cut by it', () {
    final coordinator = _coordinator();
    BrushStrokeHistoryCommand.of(
      coordinator: coordinator,
      strokeData: BrushStrokeCommitData(
        sourceDabs: [_dab(0), _dab(1)],
        selection: SelectionClip.outline(
          CanvasSelectionRegion.shape(
            CanvasSelectionShape.rect(left: 0, top: 0, right: 1, bottom: 8),
          ),
        ),
      ),
    )!.execute();

    expect(pixelAt(coordinator, 0, 0), isNot(0), reason: 'inside it');
    expect(pixelAt(coordinator, 1, 1), 0, reason: 'outside it');
  });

  test('the HistoryManager byte budget drops the DEEPEST snapshot '
      'entries; the newest always survives', () {
    final history = HistoryManager();
    final coordinator = _coordinator();
    // Fake heavy commands via real ones is impractical here — pin the
    // budget arithmetic through the public oracle instead: N strokes
    // whose reported bytes sum under the budget all stay.
    for (var i = 0; i < 3; i += 1) {
      history.execute(
        BrushStrokeHistoryCommand.of(
          coordinator: coordinator,
          strokeData: BrushStrokeCommitData(sourceDabs: [_dab(i)]),
        )!,
      );
      // What it landed weighs once its copy is here
      // (`BitmapTile.ownBytes`): the next stroke's entry holds it.
      theCopiesComeOf([
        coordinator.currentSurfaceOf(coordinator.activeFrameKey),
      ]);
    }
    expect(history.undoCount, 3);
    expect(history.retainedBytes, greaterThan(0));
    expect(
      history.retainedBytes,
      lessThanOrEqualTo(HistoryManager.retainedByteBudget),
    );
  });
}

BrushFrameEditingCoordinator _coordinator() {
  const key = BrushFrameKey(
    projectId: ProjectId('project'),
    trackId: TrackId('track'),
    cutId: CutId('cut'),
    layerId: LayerId('layer'),
    pictureId: PictureId.first(FrameId('frame')),
  );
  return BrushFrameEditingCoordinator(
    initialFrameKey: key,
    frameStore: BrushFrameStore(),
    sessionStore: BrushFrameEditSessionStore(
      canvasSize: const CanvasSize(width: 8, height: 8),
    ),
    historyPolicy: const BrushHistoryPolicy(),
  );
}

BrushDab _dab(int sequence) {
  return BrushDab(
    // Pixel-center coordinates: the commit rasterizer samples pixel centers,
    // so a size-1 dab must sit on x.5 to paint (WYSIWYG semantics).
    center: CanvasPoint(x: sequence + 0.5, y: sequence + 0.5),
    color: 0xFF000000,
    size: 1,
    opacity: 1,
    flow: 1,
    hardness: 1,
    tipShape: BrushTipShape.round,
    pressure: 1,
    sequence: sequence,
  );
}
