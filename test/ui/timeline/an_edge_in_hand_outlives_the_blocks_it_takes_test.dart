import 'dart:collection';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart' show offsetAlong;
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/timeline/timeline_row_edit_chrome.dart'
    show TimelineRowEditChromePainter;

import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';
import 'timeline_row_chrome_probe.dart';

/// 🗣️I-237 (검증/서피스 12-23): pulled over the block ahead, the front edge of
/// a direction row's or a transition row's LAST block let go of itself as
/// that block went — brought back, it stayed gone; pulled on, the edge stayed
/// where it was. A grip was a widget named by its block's place on the row,
/// and the last place went with the block. Between two rows whose blocks
/// stood on, the accent was worn by another block's grip.
///
/// Every row hangs its grips on its one chrome now, and the edge in hand is
/// found by its place counted from the side no block is taken on.
void main() {
  const cutId = CutId('cut');
  const canvas = CanvasSize(width: 640, height: 360);

  Frame drawing(String id) => Frame(id: FrameId(id), duration: 2, name: id);

  /// Two blocks of two frames, on 4 and on 8.
  Map<int, TimelineExposure> twoBlocks(String of) => {
    4: TimelineExposure.drawing(FrameId('$of-1'), length: 2),
    8: TimelineExposure.drawing(FrameId('$of-2'), length: 2),
  };

  Project project() => Project(
    id: const ProjectId('edges'),
    name: 'Edges',
    createdAt: DateTime.utc(2026, 12, 23),
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'V1',
        cuts: [
          Cut(
            id: cutId,
            name: '1',
            duration: 24,
            canvasSize: canvas,
            layers: [
              Layer(
                id: const LayerId('draw'),
                name: 'A',
                frames: [drawing('draw-1'), drawing('draw-2')],
                timeline: twoBlocks('draw'),
              ),
              Layer(
                id: const LayerId('direction'),
                name: 'CAM',
                kind: LayerKind.instruction,
                frames: const [],
                timeline: const {},
                instructions: const {
                  4: InstructionEvent(instructionId: 'pan', length: 2),
                  8: InstructionEvent(instructionId: 'pan', length: 2),
                },
              ),
            ],
          ),
        ],
        seLayers: [
          Layer(
            id: const LayerId('sound'),
            name: 'S1',
            kind: LayerKind.se,
            frames: [drawing('sound-1'), drawing('sound-2')],
            timeline: twoBlocks('sound'),
          ),
        ],
      ),
    ],
  );

  /// The transition row's two fades, written as its own verb writes them.
  Future<void> fade(WidgetTester tester, EditorSessionManager session) async {
    session.transitions.updateTransitionInstructions(
      SplayTreeMap<int, InstructionEvent>.from({
        4: const InstructionEvent(instructionId: 'fi', length: 2),
        8: const InstructionEvent(instructionId: 'fo', length: 2),
      }),
    );
    await tester.pumpAndSettle();
  }

  for (final (surface, :axis, :rows) in [
    (
      'timeline',
      axis: Axis.horizontal,
      rows: ['draw', 'direction', 'sound', 'transition'],
    ),
    (
      'xsheet',
      axis: Axis.vertical,
      rows: ['draw', 'direction', 'sound', 'transition'],
    ),
    ('storyboard', axis: Axis.horizontal, rows: ['sound', 'transition']),
  ]) {
    for (final row in rows) {
      group('$surface, the $row row', () {
        late EditorSessionManager session;
        late String id;

        Future<void> open(WidgetTester tester) async {
          session = surface == 'storyboard'
              ? await pumpStoryboardHost(
                  tester,
                  project(),
                  surface: const Size(1200, 500),
                )
              : await pumpTimelineHost(
                  tester,
                  project(),
                  surface: const Size(1400, 1000),
                  orientation: axis == Axis.vertical
                      ? TimelineOrientation.vertical
                      : TimelineOrientation.horizontal,
                );
          await fade(tester, session);
          id = row == 'transition'
              ? session.activeTrack.transitionLayer.id.value
              : row;
        }

        /// The row's blocks as it shows them.
        List<(int, int)> blocks(WidgetTester tester) => [
          for (final block in timelineRowChromePainter(
            tester,
            id,
            prefix: surface,
          )!.resolver.gripBlocks)
            (block.startIndex, block.endIndexExclusive),
        ];

        ({String? hovered, String? dragging}) lit(WidgetTester tester) {
          final painter = timelineRowChromePainter(
            tester,
            id,
            prefix: surface,
          )!;
          return (
            hovered: painter.hoveredId,
            dragging: painter.draggingGripId,
          );
        }

        String front(int ordinal) => 'block-edge-grip-start-$id-$ordinal';

        /// A mouse holding the front edge of the block at [ordinal], and what
        /// takes it [frames] on.
        Future<(TestGesture, Future<void> Function(int frames))> hold(
          WidgetTester tester,
          int ordinal,
        ) async {
          final at = timelineRowChromeCenter(
            tester,
            id,
            front(ordinal),
            prefix: surface,
          );
          final cell = timelineRowChromePainter(
            tester,
            id,
            prefix: surface,
          )!.geometry.value.frameCellExtent;
          final hand = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await hand.addPointer(location: at);
          addTearDown(hand.removePointer);
          await tester.pump();
          await hand.down(at);
          await tester.pump();
          return (
            hand,
            (int frames) async {
              for (var step = 0; step < frames.abs(); step += 1) {
                await hand.moveBy(
                  offsetAlong(axis, along: cell * frames.sign, across: 0),
                );
                await tester.pump();
              }
            },
          );
        }

        testWidgets('pulled over the block ahead, the last block\'s front '
            'edge goes on: the block comes back as the hand does, and the '
            'edge pulled further grows it further — one undo', (tester) async {
          await open(tester);
          expect(blocks(tester), [(4, 6), (8, 10)], reason: '⛔premise');
          final depth = session.historyManager.undoCount;

          final (hand, pull) = await hold(tester, 1);
          await pull(-3);
          expect(blocks(tester), [(4, 5), (5, 10)], reason: '⛔premise');
          expect(lit(tester).dragging, front(1));

          await pull(-1);
          expect(blocks(tester), [(4, 10)], reason: 'the one ahead is gone');
          expect(
            lit(tester),
            (hovered: null, dragging: front(0)),
            reason: 'the edge in hand, by the place its block has now',
          );

          await pull(4);
          expect(blocks(tester), [(4, 6), (8, 10)], reason: 'and back');
          expect(lit(tester).dragging, front(1));

          await pull(-5);
          expect(blocks(tester), [(3, 10)], reason: 'and further');
          expect(session.historyManager.undoCount, depth);

          await hand.up();
          await tester.pumpAndSettle();
          expect(blocks(tester), [(3, 10)]);
          expect(lit(tester), (hovered: front(0), dragging: null));
          expect(session.historyManager.undoCount, depth + 1);

          session.undo();
          await tester.pumpAndSettle();
          expect(blocks(tester), [(4, 6), (8, 10)]);
        });

        testWidgets('pushed back past its own block and on into the last, '
            'and past that, the edge goes on too', (tester) async {
          await open(tester);
          final depth = session.historyManager.undoCount;

          final (hand, pull) = await hold(tester, 0);
          await pull(5);
          expect(blocks(tester), [(9, 10)], reason: 'its own block is gone');
          expect(lit(tester).dragging, front(0));

          await pull(1);
          expect(blocks(tester), isEmpty);
          expect(lit(tester), (hovered: null, dragging: null));

          await pull(-6);
          expect(blocks(tester), [(4, 6), (8, 10)]);
          expect(lit(tester).dragging, front(0));

          await hand.up();
          await tester.pumpAndSettle();
          expect(session.historyManager.undoCount, depth);
        });
      });
    }
  }

  // Zoomed out a grip is wider than a frame, so the pointer never leaves it
  // as it steps: no way in tells the row what it rests on.
  testWidgets('let go, the pointer rests on the edge it held — never on the '
      'next block\'s, by the name its own had', (tester) async {
    final base = project();
    final track = base.tracks.single;
    final cut = track.cuts.single;
    final draw = cut.layers.first;
    await pumpTimelineHost(
      tester,
      base.copyWith(
        tracks: [
          track.copyWith(
            cuts: [
              cut.copyWith(
                layers: [
                  draw.copyWith(
                    frames: [...draw.frames, drawing('draw-3')],
                    timeline: const {
                      7: TimelineExposure.drawing(FrameId('draw-1'), length: 1),
                      8: TimelineExposure.drawing(FrameId('draw-2'), length: 6),
                      16: TimelineExposure.drawing(
                        FrameId('draw-3'),
                        length: 6,
                      ),
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      pixelsPerFrame: 4,
    );
    TimelineRowEditChromePainter chrome() =>
        timelineRowChromePainter(tester, 'draw')!;
    String front(int ordinal) => 'block-edge-grip-start-draw-$ordinal';
    final box = timelineRowChromeGlobalRect(tester, 'draw', front(1));
    expect(chrome().geometry.value.frameCellExtent, 4, reason: '⛔premise');
    expect(box.width, greaterThan(6), reason: '⛔premise');

    final hand = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await hand.addPointer(location: box.center);
    addTearDown(hand.removePointer);
    await tester.pump();
    expect(chrome().hoveredId, front(1), reason: '⛔premise');
    await hand.down(box.center);
    await hand.moveBy(const Offset(-3, 0));
    await tester.pump();
    expect(
      [for (final block in chrome().resolver.gripBlocks) block.startIndex],
      [7, 16],
      reason: '⛔premise: the one ahead is taken',
    );
    await hand.up();
    await tester.pump();
    expect(chrome().hoveredId, front(0));
  });
}
