import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/point_bounds.dart';
import '../../models/brush_frame_key.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../dialogs/unread_cel_window.dart';
import '../editor_session_manager.dart';
import '../input/control_press_claim.dart';
import '../told_outside_the_build.dart';
import '../text/app_strings.dart';
import '../widgets/app_icon_button.dart';
import 'canvas_target_pill.dart';
import 'canvas_viewport_offset.dart';

/// The warning the canvas wears while a cel of the frame it stands on
/// could not be read ([LayerStack.celsThatCannotBeReadAt] — the cels whose
/// blocks go red): 「읽지 못한 그림 n」 on the canvas's pill under its paper
/// ([CanvasTargetPill], the transform box's and the resized canvas's);
/// pressed, the window of such pictures lists them, named as it names
/// them ([UnreadPictures.nameOf]). It goes by itself once they read —
/// the app reads them again meanwhile (`UnreadCelsReadAgain`).
///
/// 🗣️an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read-Q6
/// a (유저 2026-12-18: 「a로하자」). ↩️The frame showed white paper and said
/// nothing (검증/서피스 12-18) — the red of its block on the timeline was
/// all there was, and only where the timeline was open.
///
/// ⚠️It comes and goes with what it warns of: a warning, the exception to
/// the slot that is always kept (CLAUDE.md), floating over the canvas as
/// its other pills do — it moves nothing.
class UnreadCelsPill extends StatefulWidget {
  const UnreadCelsPill({
    super.key,
    required this.session,
    required this.viewport,
    required this.canvasSize,
  });

  final EditorSessionManager session;
  final CanvasViewport viewport;

  /// The paper the pill stands under.
  final CanvasSize canvasSize;

  @override
  State<UnreadCelsPill> createState() => _UnreadCelsPillState();
}

class _UnreadCelsPillState extends State<UnreadCelsPill> {
  EditorSessionManager get session => widget.session;

  /// What can move the cels it counts: the frame and the cut it stands on,
  /// a making that threw and was noted, a kept read that would not.
  late Listenable _moved = _movedOf(session);

  static Listenable _movedOf(EditorSessionManager session) =>
      Listenable.merge([
        session,
        session.layerStack.celTintRevision,
        session.renderCaches.brushFrameStore.refusedThisMomentMoved,
      ]);

  @override
  void initState() {
    super.initState();
    _moved.addListener(_heard);
  }

  @override
  void didUpdateWidget(UnreadCelsPill old) {
    super.didUpdateWidget(old);
    if (!identical(old.session, session)) {
      _moved.removeListener(_heard);
      _moved = _movedOf(session)..addListener(_heard);
    }
  }

  @override
  void dispose() {
    _moved.removeListener(_heard);
    super.dispose();
  }

  /// A read that would not can be heard mid-build: the pill is built again
  /// once the frame is done ([tellOutsideTheBuild]).
  void _heard() => tellOutsideTheBuild(() {
    if (mounted) {
      setState(() {});
    }
  });

  @override
  Widget build(BuildContext context) {
    final cels = session.layerStack.celsThatCannotBeReadAt(
      session.currentFrameIndex,
    );
    if (cels.isEmpty) {
      return const SizedBox.shrink();
    }
    void open() => _listThem(context, cels);
    final words = AppText.strings.unreadCelsOnTheCanvasTemplate.replaceAll(
      '{count}',
      '${cels.length}',
    );
    final viewport = widget.viewport;
    final canvasSize = widget.canvasSize;
    return CanvasTargetPill(
        keyValue: 'unread-cels-pill',
        target: pointsBounds([
          viewport.canvasToViewportOffset(CanvasPoint(x: 0, y: 0)),
          viewport.canvasToViewportOffset(
            CanvasPoint(
              x: canvasSize.width.toDouble(),
              y: canvasSize.height.toDouble(),
            ),
          ),
        ]),
        children: [
          AppIconButton(
            keyValue: 'unread-cels-pill-list',
            tooltip: words,
            icon: const Icon(Icons.error_outline),
            onPressed: open,
          ),
          ControlPressClaim(
            onPressed: open,
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(
                words,
                key: const ValueKey<String>('unread-cels-pill-words'),
                style: const TextStyle(fontSize: 12),
              ),
          ),
        ),
      ],
    );
  }

  /// The window of pictures that would not read, of [cels]: their names
  /// and why, and one way — 닫기 — for a list is what was asked of it.
  void _listThem(BuildContext context, List<BrushFrameKey> cels) {
    final store = session.renderCaches.brushFrameStore;
    final misses = [
      for (final cel in cels)
        if (store.holdsAt(cel, widget.canvasSize)) store.unreadNow(cel),
    ];
    unawaited(
      askOfAnUnreadCel(
        context,
        what: [for (final cel in cels) session.unreadPictures.nameOf(cel)],
        why: misses.isEmpty ? '' : unreadCelWhyWords(misses),
        ways: [
          UnreadCelWay(
            label: AppText.strings.commonClose,
            key: const ValueKey<String>('unread-cel-close'),
            tooltip: '',
            press: () async => true,
            walksAway: true,
          ),
        ],
      ),
    );
  }
}
