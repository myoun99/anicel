import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/reference_swap.dart' show referenceSwapFor;
import '../editor_session_manager.dart';
import '../import/read_media_again.dart';
import '../import/swap_reference_rows.dart';
import '../input/control_press_claim.dart';
import '../media/media_asset_pool_state.dart';
import '../media/media_pool_chooser.dart' show MediaFileChooser;
import '../text/app_strings.dart';
import '../theme/app_theme.dart';
import '../widgets/anchored_popup.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/ellipsis_text.dart';
import 'movie_source_shortfall.dart';
import 'rasterize_reference_rows.dart';

/// The reference button's popover (유저 2026-09-11, 미디어 배치 라운드 3~6):
/// the button does not bake — it opens this, and the bake is the one button
/// inside it, 「래스터라이즈 · N장」 — the reference header's RASTERIZE, the
/// same rows the one way ([rasterizeReferenceRows]).
///
/// 🗣️I-205 (유저 2026-12-09): 「레이어의 참조버튼에 전처럼 래스터라이즈버튼
/// 되돌리고」. ↩️It left from 2026-11-05 by I-120-Q11's note (「참조 버튼의
/// 래스터라이즈 버튼은 삭제 … 그래서 하나만 남기도록」), the header the one
/// door; the header keeps its own.
///
/// The first line names the file beside its POOL state (`bg_street.png ·
/// 품음`), because 「참조」 means two things and the popover says which one
/// the file is (round 5). When the press acts on several rows it says so
/// instead — the mockup's 「선택한 레이어」.
const double layerReferencePopoverWidth = 236;
const double layerReferencePopoverHeight = 72;

/// One caption line taller — the window when it has to say the row runs
/// past its source (유저 2026-09-12: 「팝오버 항목중 하나로 내용 띄우도록」).
///
/// ⚠️MEASURED, not guessed: the body is 60 without the line and 76 with it,
/// and the window carries 12 around the body — so this is 88 exactly, the
/// same way [layerReferencePopoverHeight] is 72. A window with slack in it
/// would hide the day the line stops fitting.
const double layerReferencePopoverShortHeight = 88;

Future<void> showLayerReferencePopover(
  BuildContext anchorContext, {
  required EditorSessionManager session,
  required LayerId layerId,
  MediaFileChooser? chooseFile,
}) async {
  // 🚨MEASURED ONCE, HERE, AND CARRIED IN. The window's height is settled
  // before it opens, so the line it makes room for has to be the same line
  // the body draws — 「자리는 항상 예약하고 내용만 바꾼다」. Were the body to
  // ask again as it built, a fact landing mid-life would add a line to a
  // window already sized without it.
  final shortfall = layerReferenceShortfall(session, layerId);
  // Whether the refresh finds a file ([MediaPool.readsAgain]), looked for
  // anew: the window hears it as the pool does.
  unawaited(session.mediaPool.refreshMediaExistence());
  // 🚨A PRESS RUNS ONCE THE WINDOW IS GONE, from the navigator's own
  // context. Closing is `maybePop`, which waits a microtask before it pops
  // — and a press that put its wait window up in that microtask made the
  // navigator forget the pop (`NavigatorState.maybePop`: 「something
  // happened to our history in the meantime」): the popover stood under the
  // wait window and stayed, empty, after it (I-205, measured on the read
  // again's press). The popover's own context goes with it, and the
  // anchor's with the row a rasterize takes, so neither could say what a
  // press left after its window.
  final host = Navigator.of(anchorContext).context;
  _Press? pressed;
  await showAnchoredPopup<void>(
    anchorContext,
    label: 'layer-reference',
    width: layerReferencePopoverWidth,
    height: shortfall > 0
        ? layerReferencePopoverShortHeight
        : layerReferencePopoverHeight,
    builder: (context, close) => _LayerReferencePopover(
      session: session,
      layerId: layerId,
      shortfall: shortfall,
      chooseFile: chooseFile,
      press: (work) {
        pressed = work;
        close();
      },
    ),
  );
  if (pressed case final work? when host.mounted) {
    await work(host);
  }
}

/// What a button of the popover does once it has closed
/// ([showLayerReferencePopover]), from a context that outlives it.
typedef _Press = Future<void> Function(BuildContext host);

/// The WORST shortfall among the rows a press on [pressedId] acts on, in
/// project frames, or 0 when every one of them fits its file.
///
/// The worst rather than the sum: the number names how far past its source
/// one row runs, and adding two rows' overruns would name nothing at all.
int layerReferenceShortfall(
  EditorSessionManager session,
  LayerId pressedId,
) {
  var worst = 0;
  for (final layer in layerReferenceTargets(session, pressedId)) {
    final shortfall = movieSourceShortfall(session, layer);
    if (shortfall > worst) {
      worst = shortfall;
    }
  }
  return worst;
}

/// The REFERENCE rows a press on [pressedId] bakes, in stack order: the rows
/// the press acts on (`RowSelection.rowsActedOnBy` — 「선택 안에서 누르면
/// 선택 전체, 밖에서 누르면 그것만」) that still point at a file.
List<Layer> layerReferenceTargets(
  EditorSessionManager session,
  LayerId pressedId,
) {
  final ids = session.rowSelectionVerbs.rowsActedOnBy(pressedId);
  return [
    for (final layer in session.layers)
      if (ids.contains(layer.id) && layer.mediaReference != null) layer,
  ];
}

class _LayerReferencePopover extends StatelessWidget {
  const _LayerReferencePopover({
    required this.session,
    required this.layerId,
    required this.shortfall,
    required this.chooseFile,
    required this.press,
  });

  final EditorSessionManager session;
  final LayerId layerId;

  /// Where 「참조 대상 바꾸기」 picks its file — null leaves it dark.
  final MediaFileChooser? chooseFile;

  /// Project frames the worst row runs past its source, 0 when none does —
  /// measured by [showLayerReferencePopover], because the window's height
  /// was reserved from this very number.
  final int shortfall;

  /// Closes the window, and [work] runs once it is gone.
  final void Function(_Press work) press;

  @override
  Widget build(BuildContext context) {
    // Listening keeps the window honest while it is open: an undo, or the
    // header's rasterize, can change what it would bake.
    return AnimatedBuilder(
      animation: session,
      builder: (context, _) {
        final targets = layerReferenceTargets(session, layerId);
        if (targets.isEmpty) {
          return const SizedBox.shrink();
        }
        return _body(context, targets);
      },
    );
  }

  Widget _body(BuildContext context, List<Layer> targets) {
    final strings = AppText.strings;
    // ⛔No `Material` of its own — the anchored popup carries the window.
    return Padding(
      key: const ValueKey<String>('layer-reference-popover'),
      padding: AnchoredPopupText.bodyPadding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EllipsisText(
            _sourceLine(targets),
            key: const ValueKey<String>('layer-reference-source'),
            maxLines: 1,
            style: AnchoredPopupText.caption,
          ),
          // The red button's OWN WORDS. The rail can only go red; pressing
          // it is how the user asks what is red about it, so the detail
          // lives here as one more item and nowhere else.
          if (shortfall > 0) ...[
            const SizedBox(height: 2),
            EllipsisText(
              AppText.strings.tlReferenceSourceShort(shortfall),
              key: const ValueKey<String>('layer-reference-source-short'),
              maxLines: 1,
              style: AnchoredPopupText.caption.copyWith(
                color: AppColors.danger,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: _RasterizeButton(
                  // The header's word for the same verb, and what the bake
                  // would LEAVE ([rasterizeCelCount]).
                  label:
                      '${strings.tlRasterizeFxTemplate.replaceAll('{name}', strings.tlReferenceGroup)}'
                      ' · ${strings.exCelCount(rasterizeCelCount(session, targets))}',
                  // A movie is decoded frame by frame behind the wait window;
                  // rows whose pixels are already cels land at once.
                  onPressed: () => press(
                    (host) => rasterizeReferenceRows(host, session, targets),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _readAgainButton(targets),
              const SizedBox(width: 6),
              _swapButton(targets),
            ],
          ),
        ],
      ),
    );
  }

  /// The rows' files read again as they are now ([readMediaAgain]) — the
  /// pool's file menu's own press. Dark where none of them is there to be
  /// read.
  ///
  /// 🗣️I-205 (유저 2026-12-09 「거기에 추가로 갱신버튼」) and its Q1
  /// (「품기에선 「원본에서 다시 품기」」): beside the rasterize, the window
  /// as high as it was.
  Widget _readAgainButton(List<Layer> targets) {
    final paths = {
      for (final layer in targets) layer.mediaReference!.assetPath,
    };
    return AppIconButton(
      keyValue: 'layer-reference-read-again',
      tooltip: AppText.strings.mediaReadAgain,
      icon: const Icon(Icons.refresh),
      outlined: true,
      // MEASURED: a 20 box stands 28 high in the row — the rasterize's own
      // height ([_RasterizeButton]) — so the window measured round the row
      // stays as tall as it was (24 stood 32, and the window grew by 4).
      size: const AppIconButtonBox(width: 20, height: 20, iconSize: 16),
      onPressed: paths.any(session.mediaPool.readsAgain)
          ? () => press((host) => readMediaAgain(host, session, paths))
          : null,
    );
  }

  /// 🗣️I-222 (유저 2026-12-13): 「참조 대상 바꾸기」 — 「기존에 드래그드롭으로
  /// 참조변경하는 기능 있으니 통일할거 통일」: the file picked in the pool's
  /// view (-Q1 「풀 보기를 담은 작은 창」) is shown by the rows the press acts
  /// on, as a file let go on one of them is ([swapReferenceRows]). A file
  /// is taken where one of them takes it (`referenceSwapFor`, the drop's
  /// judge) — the others are left as they are. Dark where the host has no
  /// pool to show, or the pool holds no file one of them would take.
  Widget _swapButton(List<Layer> targets) {
    bool takes(String path) =>
        targets.any((layer) => referenceSwapFor(layer, path) != null);
    final choose = chooseFile;
    final any = session.mediaPool.mediaAssets.any(
      (asset) => takes(asset.path),
    );
    return AppIconButton(
      keyValue: 'layer-reference-swap',
      tooltip: AppText.strings.tlReferenceSwap,
      icon: const Icon(Icons.swap_horiz),
      outlined: true,
      // The refresh's box, so the row stands as high as it did.
      size: const AppIconButtonBox(width: 20, height: 20, iconSize: 16),
      onPressed: choose == null || !any
          ? null
          : () => press((host) async {
              final path = await choose(host, takes);
              if (path != null && host.mounted) {
                await swapReferenceRows(host, session, [
                  for (final layer in targets) layer.id,
                ], path);
              }
            }),
    );
  }

  String _sourceLine(List<Layer> targets) {
    if (targets.length > 1) {
      return AppText.strings.tlSelectedLayers;
    }
    final layer = targets.single;
    final path = layer.mediaReference!.assetPath;
    final asset = session.mediaPool.mediaAssets
        .where((candidate) => candidate.path == path)
        .firstOrNull;
    return asset == null
        ? layer.name
        : '${asset.name} · ${mediaAssetPoolState(asset)}';
  }
}

/// The popover's one action, as the mockup drew it: the window's accent
/// fill. Pressed inside and released inside — a popover is not a rail row.
class _RasterizeButton extends StatelessWidget {
  const _RasterizeButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ControlPressClaim(
      onPressed: onPressed,
      child: FilledButton(
        key: const ValueKey<String>('layer-reference-rasterize'),
        onPressed: silentPress(onPressed),
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 28),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          textStyle: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: EllipsisText(label, maxLines: 1),
      ),
    );
  }
}
