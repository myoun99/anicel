import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/brush_frame_key.dart';
import '../../models/canvas_size.dart';
import '../../services/brush_frame_store.dart' show CelUnreadableNow;
import '../dialogs/unread_cel_window.dart';
import '../editor_session_manager.dart';
import '../told_outside_the_build.dart';
import '../text/app_strings.dart';
import 'canvas_warning_pill.dart';

/// The warnings the canvas wears of the pictures of the frame it stands on:
/// one of those that read and are not what was saved
/// ([LayerStack.celsNotAsSavedAt], [_CelsNotAsSavedPill]), and one while a
/// cel could not be read ([LayerStack.celsThatCannotBeReadAt] — the cels whose
/// blocks go red), on the pill of such pictures ([UnreadPicturesPill]). It
/// goes by itself once they read — the app reads them again meanwhile
/// (`UnreadCelsReadAgain`).
///
/// 🗣️an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read-Q6
/// a (유저 2026-12-18: 「a로하자」). ↩️The frame showed white paper and said
/// nothing (검증/서피스 12-18) — the red of its block on the timeline was
/// all there was, and only where the timeline was open.
///
/// ⚠️It comes and goes with what it warns of: a warning, the exception to
/// the slot that is always kept (CLAUDE.md), floating over the canvas as
/// its other pills do — it moves nothing.
///
/// Where it stands is the panel's to say ([BrushCanvasPanel.warning]): one
/// place in what is seen of the canvas, wherever the paper is.
class UnreadCelsPill extends StatefulWidget {
  const UnreadCelsPill({
    super.key,
    required this.session,
    required this.turned,
    required this.canvasSize,
  });

  final EditorSessionManager session;

  /// Told as the canvas is turned to another frame: a step inside a cut is
  /// no news of the session's.
  final Listenable turned;

  /// The paper the cels it counts lie on.
  final CanvasSize canvasSize;

  @override
  State<UnreadCelsPill> createState() => _UnreadCelsPillState();
}

class _UnreadCelsPillState extends State<UnreadCelsPill> {
  EditorSessionManager get session => widget.session;

  /// What can move the cels it counts: the frame and the cut it stands on,
  /// a making that threw and was noted, a kept read that would not.
  late Listenable _moved = _movedOf(widget);

  static Listenable _movedOf(UnreadCelsPill pill) => Listenable.merge([
    pill.session,
    pill.turned,
    pill.session.layerStack.celTintRevision,
    pill.session.renderCaches.brushFrameStore.refusedThisMomentMoved,
    pill.session.renderCaches.brushFrameStore.notAsSavedMoved,
  ]);

  @override
  void initState() {
    super.initState();
    _moved.addListener(_heard);
  }

  @override
  void didUpdateWidget(UnreadCelsPill old) {
    super.didUpdateWidget(old);
    if (!identical(old.session, session) ||
        !identical(old.turned, widget.turned)) {
      _moved.removeListener(_heard);
      _moved = _movedOf(widget)..addListener(_heard);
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
    final at = session.currentFrameIndex;
    final cels = session.layerStack.celsThatCannotBeReadAt(at);
    final store = session.renderCaches.brushFrameStore;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        UnreadPicturesPill(
          session: session,
          cels: cels,
          misses: () => [
            for (final cel in cels)
              if (store.holdsAt(cel, widget.canvasSize)) store.unreadNow(cel),
          ],
        ),
        _CelsNotAsSavedPill(
          session: session,
          cels: session.layerStack.celsNotAsSavedAt(at),
        ),
      ],
    );
  }
}

/// 「데이터가 바뀐 그림 n」 of [cels] on the canvas's warning pill — nothing
/// while there are none; pressed, the window that says what they are and
/// asks what is to be made of them ([askOfCelsNotAsSaved]).
///
/// 🗣️a-torn-picture-in-the-project-file-stops-every-save-Q1 (유저
/// 2026-12-25): 「보여 주고 알린다」 — the picture is on the canvas as it
/// reads, and stays told till a person says.
class _CelsNotAsSavedPill extends StatelessWidget {
  const _CelsNotAsSavedPill({required this.session, required this.cels});

  final EditorSessionManager session;
  final List<BrushFrameKey> cels;

  @override
  Widget build(BuildContext context) {
    if (cels.isEmpty) {
      return const SizedBox.shrink();
    }
    return CanvasWarningPill(
      name: 'changed-cels-pill',
      words: AppText.strings.changedCelsOnTheCanvasTemplate.replaceAll(
        '{count}',
        '${cels.length}',
      ),
      onOpen: () => _ask(context),
    );
  }

  void _ask(BuildContext context) {
    // The canvas this stands on made it as it was built.
    final coordinator = session.pixelEditing.coordinator;
    if (coordinator == null) {
      return;
    }
    unawaited(
      askOfCelsNotAsSaved(
        context,
        cels: CelsNotAsSaved(
          coordinator,
          cels,
          cacheInvalidationSink: session.renderCaches.cacheInvalidationHub,
          history: session.historyManager,
        ),
        what: [for (final cel in cels) session.unreadPictures.nameOf(cel)],
      ),
    );
  }
}

/// 「읽지 못한 그림 n」 of [cels] on the canvas's warning pill
/// ([CanvasWarningPill]) — nothing while there are none; pressed, the
/// window of such pictures lists them, named as it names them
/// ([UnreadPictures.nameOf]), and says why.
///
/// ONE for the canvas ([UnreadCelsPill]) and the export window's preview
/// (`ExportPreviewPanel`): the preview of a frame whose picture would not
/// read says so in the canvas's words.
class UnreadPicturesPill extends StatelessWidget {
  const UnreadPicturesPill({
    super.key,
    required this.session,
    required this.cels,
    required this.misses,
  });

  final EditorSessionManager session;

  /// The cels whose pictures would not read.
  final List<BrushFrameKey> cels;

  /// Why they would not, asked as the window is put up.
  final List<CelUnreadableNow> Function() misses;

  @override
  Widget build(BuildContext context) {
    if (cels.isEmpty) {
      return const SizedBox.shrink();
    }
    final words = AppText.strings.unreadCelsOnTheCanvasTemplate.replaceAll(
      '{count}',
      '${cels.length}',
    );
    return CanvasWarningPill(
      name: 'unread-cels-pill',
      words: words,
      onOpen: () => _listThem(context),
    );
  }

  /// The window of pictures that would not read, of [cels]: their names
  /// and why, and one way — 닫기 — for a list is what was asked of it.
  void _listThem(BuildContext context) {
    final misses = this.misses();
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
