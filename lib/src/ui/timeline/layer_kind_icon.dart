import 'package:flutter/material.dart';

import '../../models/layer_kind.dart';

/// The row kind icon (shared by the rail rows and the legend's kind-solo
/// flyout, R4 #8).
IconData layerKindIcon(LayerKind kind) {
  return switch (kind) {
    // The framed-picture glyph: a CEL. 유저 2026-08-12 — the brush was the
    // odd one out, and not because of how it looked: every other kind here
    // names WHAT THE ROW IS (a book, a photo, a note, a camera) while this
    // one named the TOOL you draw it with. A row is a noun.
    //
    // 🚨F-6, decided 2026-08-26 — and it came out the other way round from
    // how the round was framed. The plan was "the animation row takes the
    // picture glyph, the image row gets something new"; the user looked at
    // the candidates and swapped which row moved:
    //
    // > 「이미지는 지금의 액자 그림을 그냥 다시 이미지레이어 아이콘으로 하고,
    // > **겹친 장을 애니메이션레이어 아이콘으로** 하자」
    //
    // ★And that reads better, which is why it is worth recording rather
    // than just applying: an ANIMATION row is several drawings — the
    // stacked sheets say exactly that — while the IMAGE row is one picture,
    // which the single framed picture already said. The row that needed a
    // new noun was the one holding many, not the one holding one.
    LayerKind.animation => Icons.filter_outlined,
    LayerKind.storyboard => Icons.auto_stories_outlined,
    LayerKind.image => Icons.image_outlined,
    LayerKind.se => Icons.music_note_outlined,
    LayerKind.instruction => Icons.theaters_outlined,
    // The cross-fade glyph: a transition span is two pictures overlapping.
    LayerKind.transition => Icons.compare_arrows_outlined,
    LayerKind.camera => Icons.videocam_outlined,
    LayerKind.folder => Icons.folder_outlined,
    // The sliders glyph: an adjustment row IS its parameters.
    LayerKind.adjustment => Icons.tune,
    // A row of a kind this build has no word for: its own warning, as its
    // name wears it.
    LayerKind.unread => Icons.warning_rounded,
  };
}
