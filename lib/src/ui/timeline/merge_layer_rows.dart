import 'dart:ui' as ui;

import 'package:collection/collection.dart' show IterableExtension;
import 'package:flutter/material.dart';

import '../../core/progress_share.dart';
import '../../models/bitmap_surface.dart';
import '../../models/cel_layers.dart';
import '../../models/cel_pictures.dart' show celLayersOf;
import '../../models/cut.dart';
import '../../models/frame_id.dart';
import '../../models/guide_transform.dart';
import '../../models/layer_id.dart';
import '../../models/pasteboard_bounds.dart' show PasteboardWall;
import '../../models/pill_subject.dart';
import '../../services/cut_frame_composite_plan.dart' show CutApart;
import '../../services/editing/layer_merge_plan.dart';
import '../../services/import/raster_cel_import.dart' show layCelPicture;
import '../dialogs/app_confirm_dialog.dart';
import '../dialogs/app_progress_dialog.dart';
import '../dialogs/unread_cel_window.dart' show takePastAnUnreadPicture;
import '../editor_session_manager.dart';
import '../export/export_frame_renderer.dart';
import '../session/cel_layer_verbs.dart';
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../shortcuts/editor_shortcut_scope.dart' show editorActionLabel;
import '../text/app_strings.dart';
import 'baked_frame_ink.dart';

/// MERGE (I-78): the selected rows made one row — asked first where the
/// merge changes how they look (Q1 「포토샵 · 클튜처럼 (+경고)」), each of
/// its pictures drawn as the rows show it (Q6) behind the one wait window
/// heavy work shows ([runWithAppProgress]), and landed as one undo step
/// ([LayerMerging.land]).
Future<void> mergeLayerRows(
  BuildContext context,
  EditorSessionManager session,
) async {
  final plan = session.layerMerging.planOfSelection();
  if (plan == null) {
    return;
  }
  final strings = AppText.strings;
  await bakeAfterAsking<LayerMergeChange>(context, session, (
    run: (
      title: plan.result.name,
      icon: Icons.merge,
      windowKey: 'layer-merge-progress',
      pictures: plan.pictures,
      land: () => session.layerMerging.land(plan),
    ),
    question: (
      slug: 'layer-merge-changes',
      title: strings.tlMergeChangesTitle,
      body: strings.tlMergeChangesBody,
      accept: editorActionLabel(EditorActionIds.editMerge),
    ),
    changes: plan.changes,
    lineOf: (change) => switch (change) {
      LayerMergeChange.blend => strings.tlMergeChangeBlend,
      LayerMergeChange.clip => strings.tlMergeChangeClip,
      LayerMergeChange.readBy => strings.tlMergeChangeReadBy,
      LayerMergeChange.folder => strings.tlMergeChangeFolder,
      LayerMergeChange.riderOver => strings.tlMergeChangeRiderOver,
      LayerMergeChange.riderUnder => strings.tlMergeChangeRiderUnder,
      LayerMergeChange.wall => strings.tlMergeChangeWall,
    },
  ));
}

/// What a bake asks before it changes how its rows look: its window's
/// [title] and [body] — keyed [confirmDialogKeys] of [slug] — answered
/// with [accept].
typedef BakeQuestion = ({
  String slug,
  String title,
  String body,
  String accept,
});

/// A bake as its press runs it ([bakeBehindTheWaitWindow]) — a MERGE's
/// (I-78), an fx RASTERIZE's (I-120): its wait window's [title] under
/// [icon], keyed [windowKey]; the [pictures] it lays, and how it [land]s.
typedef BakeRun = ({
  String title,
  IconData icon,
  String windowKey,
  List<LayerMergePicture> pictures,
  void Function() land,
});

/// A bake asked first ([bakeAfterAsking]) — a MERGE's: how it [run]s, what
/// it asks first ([question]), and a line for each of the [changes] it
/// makes to how the rows look ([lineOf]).
typedef Bake<C extends Enum> = ({
  BakeRun run,
  BakeQuestion question,
  Set<C> changes,
  String Function(C change) lineOf,
});

/// [bake] pressed: asked first where it changes how the rows look — its
/// changes in their order; none, and it goes ahead unasked — and run
/// ([bakeBehindTheWaitWindow]).
Future<void> bakeAfterAsking<C extends Enum>(
  BuildContext context,
  EditorSessionManager session,
  Bake<C> bake,
) async {
  final lines = [
    for (final change in bake.changes.sortedBy<num>((c) => c.index))
      bake.lineOf(change),
  ];
  if (lines.isNotEmpty &&
      await _accepts(context, bake.question, bake.run.icon, lines) != true) {
    return;
  }
  if (!context.mounted) {
    return;
  }
  await bakeBehindTheWaitWindow(context, session, bake.run);
}

/// [run]: each of its pictures drawn as the rows show it behind the one
/// wait window heavy work shows ([runWithAppProgress]), and landed as one
/// undo step — asked nothing first (an fx RASTERIZE's, 🗣️I-120-Q21 「경고
/// 창을 없앤다 — 묻지 않고 굽는다」), or once [bakeAfterAsking] has asked.
///
/// 🚨A cel picture the bake draws of that would not read this moment stops
/// it before it lands — the cels laid so far new ones no row shows, as an
/// undone merge leaves them ([LayerMerging.layPicture]) — and is asked of
/// ([takePastAnUnreadPicture] — -Q3 a: 취소 · 다시 읽기, baked anew once it
/// reads; what [bakeAfterAsking] asked is not asked again). ↩️It threw past
/// the window, said to no one.
Future<void> bakeBehindTheWaitWindow(
  BuildContext context,
  EditorSessionManager session,
  BakeRun run,
) => _pastAnUnreadPicture(
  context,
  session,
  windowKey: run.windowKey,
  title: run.title,
  icon: run.icon,
  lay: (report) => layBakedPictures(session, run.pictures, report),
  land: run.land,
);

/// [lay] behind the one wait window heavy work shows ([runWithAppProgress])
/// and then [land]ed — taken past a picture that would not read
/// ([takePastAnUnreadPicture]): every bake's press, a merge's of rows or of
/// blocks and an fx rasterize's.
Future<void> _pastAnUnreadPicture(
  BuildContext context,
  EditorSessionManager session, {
  required String windowKey,
  required String title,
  required IconData icon,
  required Future<void> Function(void Function(double) report) lay,
  required void Function() land,
}) => takePastAnUnreadPicture(
  context,
  () => runWithAppProgress<void>(
    context: context,
    title: title,
    titleIcon: icon,
    runningLabel: AppText.strings.bakeProgressRunning,
    windowKey: ValueKey<String>(windowKey),
    task: (report) async {
      await lay(report);
      land();
    },
  ),
  unread: session.unreadPictures,
);

/// Whether the bake goes ahead over the [lines] it changes how the rows
/// look by — null for a window walked away from.
Future<bool?> _accepts(
  BuildContext context,
  BakeQuestion question,
  IconData icon,
  List<String> lines,
) => askConfirm(
  context,
  ConfirmQuestion(
    keys: confirmDialogKeys(question.slug),
    title: question.title,
    message: question.body,
    titleIcon: icon,
    details: [
      NoticeDetails(
        heading: AppText.strings.tlMergeChanges,
        open: true,
        lines,
      ),
    ],
  ),
  accept: ConfirmChoice(question.accept),
);

/// MERGE as the shared pill's button and its key press it: whatever
/// [subject] names — the panel's ladder ([ToolbarPanelContext.mergeSubject])
/// — so the press does what its light said.
Future<void> mergeSelectionSubject(
  BuildContext context,
  EditorSessionManager session,
  PillSubject subject,
) => switch (subject) {
  PillSubject.layers => mergeLayerRows(context, session),
  PillSubject.cells => mergeBlocks(context, session),
  PillSubject.cuts || PillSubject.nothing => Future.value(),
};

/// MERGE on the frame axis (I-78 round ③, Q4): each row's blocks the band
/// holds made one block over one cel, laid of their cels as they are
/// behind the one wait window heavy work shows ([runWithAppProgress]), and
/// landed as one undo step ([LayerMerging.landBlocks]) — past a picture
/// that would not read as every bake is ([bakeBehindTheWaitWindow]).
Future<void> mergeBlocks(
  BuildContext context,
  EditorSessionManager session,
) async {
  final plans = session.layerMerging.planOfBand();
  if (plans.isEmpty) {
    return;
  }
  await _pastAnUnreadPicture(
    context,
    session,
    windowKey: 'layer-merge-progress',
    title: editorActionLabel(EditorActionIds.editMerge),
    icon: Icons.merge,
    lay: (report) => _layBlockPictures(session, plans, report),
    land: () => session.layerMerging.landBlocks(plans),
  );
}

/// MERGE DOWN inside a cel: [held] and the layer under it made one
/// ([CelLayerVerbs.mergeDownOf]), its picture what the two showed, drawn as
/// a merge of blocks draws its cels, and landed as one undo step.
Future<void> mergeInnerLayerDown(
  BuildContext context,
  EditorSessionManager session,
  CelNodeHeld held,
) async {
  final merged = session.celLayers.mergeDownOf(held);
  final cut = session.activeCutOrNull;
  if (merged == null || cut == null) {
    return;
  }
  late BitmapSurface picture;
  await _pastAnUnreadPicture(
    context,
    session,
    windowKey: 'inner-merge-progress',
    title: editorActionLabel(EditorActionIds.editMerge),
    icon: Icons.merge,
    lay: (report) async {
      final laying = _Laying(session, cut);
      try {
        picture = await laying.pictureOf(
          laying.stack(held.row, [(cel: held.cel, layers: merged.pair)]),
        );
      } finally {
        laying.dispose();
      }
    },
    land: () => session.celLayers.landMergeDown(held, merged, picture),
  );
}

/// Each of [pictures] drawn of the cut it is made from, laid on its new
/// cel in the cut that keeps it ([LayerMergePicture.into]) — a merge of a
/// track's conte rows lays each cut's own (I-78-Q20), one cut's after
/// another's. A merge's pictures, and an fx RASTERIZE's (I-120).
Future<void> layBakedPictures(
  EditorSessionManager session,
  List<LayerMergePicture> pictures,
  void Function(double) report,
) async {
  var laid = 0;
  for (final ofCut in pictures
      .groupListsBy((picture) => picture.into.id)
      .values) {
    final laying = _Laying(session, ofCut.first.into);
    try {
      for (final picture in ofCut) {
        await laying.lay(
          picture.rowId,
          picture.frameId,
          laying.draw(picture.from, picture.frameIndex),
        );
        laid += 1;
        report(doneShare(laid, pictures.length));
      }
    } finally {
      laying.dispose();
    }
  }
}

/// Each of [plans]' new cels laid of the cels it is made of, stacked as the
/// canvas stacks rows ([_Laying.stack]) — each plan's in its own cut, one
/// cut's after another's.
///
/// ↩️Each cel was drawn alone and read back whole, and Flutter drew them
/// one over another (`rasterizeOffscreen`): 🔬over two pictures where every
/// alpha meets every alpha (65,536 pixels, 2026-11-14) the canvas's stack
/// shows 37,031 of them apart from that, by 2 levels at most — none where
/// either is opaque or alone. A block merge's overlap is a picture nobody
/// saw (Q18 ⓐ), and the app has one law of laying one over another: the
/// canvas's, which a merge of rows is laid by — 🧭관제 2026-11-14 ⏳
/// 「(나) 캔버스가 줄을 쌓는 법으로」, which the user can turn back.
Future<void> _layBlockPictures(
  EditorSessionManager session,
  List<BlockMergePlan> plans,
  void Function(double) report,
) async {
  final total = plans.fold(0, (sum, plan) => sum + plan.pictures.length);
  var laid = 0;
  for (final plan in plans) {
    final laying = _Laying(session, plan.cut);
    try {
      for (final picture in plan.pictures) {
        await laying.lay(
          picture.rowId,
          picture.frameId,
          laying.stack(picture.rowId, [
            for (final cel in picture.cels)
              (cel: cel, layers: celLayersOf(plan.cut, picture.rowId, cel)),
          ]),
        );
        laid += 1;
        report(doneShare(laid, total));
      }
    } finally {
      laying.dispose();
    }
  }
}

/// What a merge lays its pictures with: each drawn over [cut]'s pasteboard
/// — what lies past the canvas is the rows' too (a pan's background) — as
/// far as the picture's world reaches into it
/// ([ExportFrameRenderer.frameOver]), on a clear ground, and laid on its
/// new cel where it lies. Of the film as it stands — an edit, no file
/// written (the renderer's `film`).
final class _Laying {
  _Laying(this.session, this.cut)
    : wall = session.pasteboardOf(cut.canvasSize),
      _renderer = ExportFrameRenderer(
        session: session,
        ground: const ui.Color(0x00000000),
        film: session.repository.requireProject,
      );

  final EditorSessionManager session;
  final Cut cut;
  final PasteboardWall wall;
  final ExportFrameRenderer _renderer;

  /// [from] at [frameIndex], over the wall: a frame on the engine, or none
  /// where nothing of it stands there.
  Future<RegionShot?> draw(CutApart from, int frameIndex) =>
      _renderer.frameOver(from, frameIndex, wall.rect);

  /// [cels] of [cut]'s [rowId] stacked bottom → top over the wall
  /// ([ExportFrameRenderer.frameOfCels]), as [draw] draws.
  Future<RegionShot?> stack(
    LayerId rowId,
    List<({FrameId cel, CelLayers layers})> cels,
  ) => _renderer.frameOfCels(cut, rowId, cels, wall.rect);

  /// The frame [drawn] laid as [cut]'s cel [frameId] of [rowId]
  /// ([pictureOf]).
  Future<void> lay(
    LayerId rowId,
    FrameId frameId,
    Future<RegionShot?> drawn,
  ) async => session.layerMerging.layPicture(
    cut,
    rowId,
    frameId,
    await pictureOf(drawn),
  );

  /// The frame [drawn] as a cel's picture, where it lies — read back where
  /// its ink is ([inkOfFrame]), an empty one where it holds none — and
  /// freed.
  Future<BitmapSurface> pictureOf(Future<RegionShot?> drawn) async {
    final shot = await drawn;
    try {
      final ink = shot == null ? null : await inkOfFrame(shot.frame);
      return ink == null
          ? BitmapSurface(canvasSize: cut.canvasSize)
          : await layCelPicture(
              picture: ink.pixels,
              canvas: cut.canvasSize,
              placement: GuideTransform(
                1,
                0,
                0,
                1,
                shot!.over.left + ink.left,
                shot.over.top + ink.top,
              ),
            );
    } finally {
      shot?.frame.free();
    }
  }

  void dispose() => _renderer.dispose();
}
