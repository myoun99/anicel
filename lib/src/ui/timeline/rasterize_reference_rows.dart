import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/progress_share.dart';
import '../../models/cel_pictures.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../services/editing/fx_bake_plan.dart' show ReferenceRidersTaking;
import '../../services/reference_move_carried.dart' show ReferenceMoveCarried;
import '../dialogs/app_confirm_dialog.dart'
    show
        ConfirmChoice,
        ConfirmQuestion,
        NoticeDetails,
        askConfirm,
        showAppNotice;
import '../dialogs/app_progress_dialog.dart';
import '../dialogs/unread_cel_window.dart' show takePastAnUnreadPicture;
import '../editor_session_manager.dart';
import '../text/app_strings.dart';
import 'merge_layer_rows.dart' show layBakedPictures;

/// How many cels rasterizing [targets] would leave behind — the number the
/// popover's button says before it spends that long (유저 2026-09-11:
/// 「래스터라이즈 · N장」). A row whose cels are made a position apiece leaves
/// one for each picture its uses show, in whichever cut it is pressed
/// ([ReferenceMoveCarried.picturesShown]): a movie, whose one held cel stands
/// for all of them (30 seconds at 24 fps is 720), and a still its fx move
/// or its uses show apart ([ReferenceMoveCarried.framed]). Any other row
/// leaves the cels it holds, which take the picture in place.
///
/// ↩️It counted the blocks of the cut it was pressed in: none in a linked cut
/// that shows the row nowhere yet, and the press made every picture the other
/// shows (2027-01-02).
int rasterizeCelCount(EditorSessionManager session, List<Layer> targets) {
  final cutId = session.activeCutOrNull?.id;
  var cels = 0;
  for (final layer in targets) {
    final way = cutId == null
        ? null
        : session.cutCommandCoordinator.referenceCarriedOf(
            cutId: cutId,
            layerId: layer.id,
          );
    cels += way != null && way.framed
        ? way.picturesShown
        : layer.frames.length;
  }
  return cels;
}

/// Asks of each of [references] — the row a stroke was pressed on, or those
/// whose cels are to hold another layer — whether it is to be rasterized, and
/// rasterizes them on a yes to every one alone (🗣️F-699). Says whether they
/// show a file no more; any other answer leaves each row a reference and the
/// press ends where it is. ↩️Each was rasterized on its own yes, and a no to
/// the second left the first rasterized for nothing (상담 2027-01-01).
Future<bool> askThenRasterize(
  BuildContext context,
  EditorSessionManager session,
  List<Layer> references,
) async {
  for (final reference in references) {
    if (!context.mounted || !await _mayRasterize(context, reference)) {
      return false;
    }
  }
  if (!context.mounted) {
    return false;
  }
  await rasterizeReferenceRows(context, session, references);
  return references.every(
    (row) => session.layerById(row.id)?.mediaReference == null,
  );
}

Future<bool> _mayRasterize(BuildContext context, Layer reference) async {
  final strings = AppText.strings;
  final yes = await askConfirm(
    context,
    ConfirmQuestion(
      keys: (
        window: const ValueKey<String>('reference-stroke-rasterize-ask'),
        decline: const ValueKey<String>('reference-stroke-rasterize-no'),
        accept: const ValueKey<String>('reference-stroke-rasterize-yes'),
      ),
      title: reference.name,
      message: strings.referenceStrokeRasterizeAsk,
    ),
    accept: ConfirmChoice(strings.guideRasterize),
  );
  return yes ?? false;
}

/// Rasterizes [targets] — the reference rows a press acts on — each the
/// way the coordinator's one answer says (`referenceLetGo`, F-374-Q7), with
/// every other use of its cels (F-374-Q10).
///
/// The rows whose move their own transform carries land at once. The rest
/// are BAKED — a movie decoded and a still its fx moves or its uses show
/// apart taken a position apiece, a still's cels drawn where the row shows
/// them. ↩️A row whose uses showed its still apart was left the reference
/// it was, and a notice said why (F-374-Q11 「막고 경고」), until
/// 🗣️I-120-Q22 parted its cels.
///
/// EVERY PRESS stands behind the one wait window this app shows for heavy
/// work ([runWithAppProgress]) — the window the placement window's bake
/// uses, because it is the same work — a row that lands at once too: the
/// window is how the press says it took (F-53: 「A quick flash IS the
/// answer」). 🗣️I-205-Q2 (유저 2026-12-09 「애초에 그런거 아니어도 전부 펜
/// 대면 한번 대기창뜨도록」) — the pen's rasterize, the reference header's
/// and the popover's are this one press. ↩️Rows that landed at once put no
/// window up.
///
/// The press is ONE undo step however its rows let go — the law the keyed
/// rows' one step already kept, asked of the whole press (I-120 ⑥-③, the
/// Surface 2026-11-07: two rows baked, three undos). ↩️Each baked row was
/// a step of its own, or more, until then.
///
/// 🚨A picture the press draws of that would not read this moment stops it
/// before anything lets go ([_readFirst]), and is asked of
/// ([takePastAnUnreadPicture] — -Q3 a: 취소 · 다시 읽기, pressed anew once
/// it reads).
Future<void> rasterizeReferenceRows(
  BuildContext context,
  EditorSessionManager session,
  List<Layer> targets,
) => takePastAnUnreadPicture(
  context,
  () => _rasterizeOnce(context, session, targets),
  unread: session.unreadPictures,
);

/// [rasterizeReferenceRows]' press, taken once.
Future<void> _rasterizeOnce(
  BuildContext context,
  EditorSessionManager session,
  List<Layer> targets,
) async {
  final cutId = session.activeCutOrNull?.id;
  if (cutId == null) {
    return;
  }
  // The bakes write a row at a time across the wait window's events, so
  // the press writes them into ONE line and puts it up once it is over, as
  // Import's does (F-405) — a batch that stopped part-way is still one
  // press.
  final line = session.historyManager.gestures.open('Rasterize layers');
  try {
    await _letGo(context, session, cutId, targets);
  } finally {
    line.close();
  }
}

/// [targets] let go, each the way `referenceLetGo` says.
Future<void> _letGo(
  BuildContext context,
  EditorSessionManager session,
  CutId cutId,
  List<Layer> targets,
) async {
  final keyed = <LayerId>[];
  final baked = <_Baked>[];
  for (final layer in targets) {
    switch (session.cutCommandCoordinator.referenceLetGoOf(
      cutId: cutId,
      layerId: layer.id,
    )) {
      // A movie is decoded either way: its door carries the moves first.
      case ReferenceMoveCarried(bakes: false, framed: false):
        keyed.add(layer.id);
      case ReferenceMoveCarried(:final framed):
        baked.add((row: layer, framed: framed));
    }
  }
  if (keyed.isNotEmpty || baked.isNotEmpty) {
    await _behindTheWindow(context, session, cutId, keyed, baked);
  }
}

/// A row a rasterize bakes, and whether its cels are made a position apiece
/// ([ReferenceMoveCarried.framed]) or take the picture in place.
typedef _Baked = ({Layer row, bool framed});

/// [keyed] let go at once and [baked] rasterized, behind the wait window,
/// one bar for the bakes — and the rows a bake refused named after it, left
/// the references they are (🗣️F-374-Q11 「막고 경고」). ↩️A refusal said
/// nothing: a press on a 겸용 cut whose uses showed a still apart did
/// nothing at all (card a-linked-still-reference-bake-does-nothing-when-
/// its-cuts-show-it-apart, 11-25).
Future<void> _behindTheWindow(
  BuildContext context,
  EditorSessionManager session,
  CutId cutId,
  List<LayerId> keyed,
  List<_Baked> baked,
) async {
  final strings = AppText.strings;
  final left = <String>[];
  final rows = keyed.length + baked.length;
  await runWithAppProgress<void>(
    context: context,
    title: rows > 1
        ? strings.tlSelectedLayers
        : baked.firstOrNull?.row.name ??
              session.layerById(keyed.single)?.name ??
              strings.tlLayer,
    titleIcon: Icons.texture_outlined,
    runningLabel: strings.bakeProgressRunning,
    windowKey: const ValueKey<String>('reference-rasterize-progress'),
    task: (report) async {
      _readFirst(session, cutId, baked);
      if (keyed.isNotEmpty) {
        session.editingCanvas.rasterizeLayerReferences(keyed);
      }
      for (var i = 0; i < baked.length; i += 1) {
        // One bar for the batch: each row fills its own share of it.
        void share(int rendered, int total) => report(
          pieceShare(
            doneShare(rendered, total),
            index: i,
            count: baked.length,
          ),
        );
        final layerId = baked[i].row.id;
        final riders = session.layerMerging.referenceRidersOf(cutId, layerId);
        final bool letGo;
        if (baked[i].framed) {
          letGo = await session.importDoors.rasterizeReferenceFrames(
            cutId: cutId,
            layerId: layerId,
            onRenderProgress: share,
          );
        } else {
          letGo = await session.importDoors.bakeReferenceAsSeen(
            cutId: cutId,
            layerId: layerId,
          );
          share(1, 1);
        }
        if (!letGo) {
          left.add(baked[i].row.name);
        } else if (riders != null) {
          await _bakeRiders(session, riders);
        }
      }
    },
  );
  if (left.isNotEmpty && context.mounted) {
    await _sayLeft(context, left);
  }
}

/// 🚨Every cel picture the press draws of — each row [baked] takes where it
/// shows it, and every row riding a row it lets go of — read before any
/// row of the press lets go: one that would not read this moment throws
/// its `CelUnreadableNow` with the project as it stood, so 취소 changes
/// nothing (-Q3 a). Read as a use: the press works on these cels, and its
/// bake finds them in hand — read once.
///
/// ↩️A bake read its row's cels as it came to it, after the rows before it
/// had let go — and the riders' after their row had: a miss there left the
/// press part-way, those rows let go and the rest still references.
void _readFirst(
  EditorSessionManager session,
  CutId cutId,
  List<_Baked> baked,
) {
  final store = session.renderCaches.brushFrameStore;
  void readEach(Cut cut, Layer row) {
    for (final picture in row.frames.expand(picturesOf)) {
      store.bakedSurfaceOrNone(
        session.brushFrameKeyForCut(cut, row.id, picture),
      );
    }
  }

  final cut = session.cutById(cutId);
  if (cut == null) {
    return;
  }
  for (final (:row, :framed) in baked) {
    if (!framed) {
      readEach(cut, row);
    }
    final riders = session.layerMerging.referenceRidersOf(cutId, row.id);
    for (final (cut: ridden, :rider)
        in riders?.ridersDrawn ?? const <({Cut cut, Layer rider})>[]) {
      readEach(ridden, rider);
    }
  }
}

/// The rows a bake refused, named in one notice.
Future<void> _sayLeft(BuildContext context, List<String> left) {
  final strings = AppText.strings;
  return showAppNotice(
    context,
    windowKey: const ValueKey<String>('reference-rasterize-left'),
    title: strings.commonNotice,
    message: strings.rasterizeLeftReferences,
    details: [
      NoticeDetails(
        left,
        heading: strings.tlLayer,
        open: true,
        oneLineEach: true,
      ),
    ],
  );
}

/// The rows riding a row a bake let go of, taken before it did ([riders]),
/// baked wearing the move it let go of — by the rule an fx RASTERIZE bakes
/// its riders by (🗣️attach-rows-lose-the-base-move-when-it-bakes-Q1, 유저
/// 2026-11-11 「어태치 줄도 같이 옮겨 놓는다」 — 「기준fx 구울떄랑
/// 같은규칙으로」): their pictures laid, then their rows landed in the
/// press's one step.
Future<void> _bakeRiders(
  EditorSessionManager session,
  ReferenceRidersTaking riders,
) async {
  final merging = session.layerMerging;
  final plan = merging.planOfReferenceRiders(riders);
  await layBakedPictures(session, plan.pictures, (_) {});
  merging.landReferenceRiders(plan);
}
