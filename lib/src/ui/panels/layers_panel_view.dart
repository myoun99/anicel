import 'package:flutter/foundation.dart' show ValueChanged, immutable;
import 'package:flutter/material.dart' show Icons;

import '../text/app_strings.dart' show AppText;
import '../widgets/panel_flyout.dart';

/// How big the layer panel's pictures stand: none, and its rows are the
/// timeline's; or beside every row's name, [height] tall — the large ones'
/// rows tall enough for [twoLines] of controls (`LayerRowCel`).
enum LayersPanelPictures {
  none(0),
  medium(34),
  large(70, twoLines: true);

  const LayersPanelPictures(this.height, {this.twoLines = false});

  final double height;
  final bool twoLines;
}

/// How the layer panel shows its rows — 🗣️유저 2026-12-29 (card
/// layers-have-a-panel-of-their-own): the cel each row stands on, or every
/// cel under its layer; those from the bottom up or down (「순서가 지금 위에
/// A1오고 아래 A6가는정렬인데, 반대로 아래에서 위로 되도록」); and the
/// pictures' size (「썸네일 없음/중간/크게 3단계 … 없음하면 타임라인처럼
/// 최대한 컴팩트한 상황」).
@immutable
final class LayersPanelView {
  const LayersPanelView({
    this.allCels = false,
    this.topDown = false,
    this.pictures = LayersPanelPictures.medium,
  });

  /// The view a file keeps; a name this build has no word for is the
  /// default's.
  factory LayersPanelView.fromJson(Object? saved) {
    const rest = LayersPanelView();
    return saved is! Map
        ? rest
        : LayersPanelView(
            allCels: saved['allCels'] == true,
            topDown: saved['topDown'] == true,
            pictures:
                LayersPanelPictures.values.asNameMap()[saved['pictures']] ??
                rest.pictures,
          );
  }

  final bool allCels;

  /// Whether a layer's first cel stands at the top of its cels — its last
  /// does otherwise.
  final bool topDown;
  final LayersPanelPictures pictures;

  LayersPanelView copyWith({
    bool? allCels,
    bool? topDown,
    LayersPanelPictures? pictures,
  }) => LayersPanelView(
    allCels: allCels ?? this.allCels,
    topDown: topDown ?? this.topDown,
    pictures: pictures ?? this.pictures,
  );

  Map<String, Object?> toJson() => {
    'allCels': allCels,
    'topDown': topDown,
    'pictures': pictures.name,
  };

  @override
  bool operator ==(Object other) =>
      other is LayersPanelView &&
      other.allCels == allCels &&
      other.topDown == topDown &&
      other.pictures == pictures;

  @override
  int get hashCode => Object.hash(allCels, topDown, pictures);
}

/// The layer panel's ⋮ — 🗣️유저 2026-12-29: 「패널의 보기전환버튼같은건
/// 기존 패널 규칙대로 점선안에 넣는방식」.
///
/// The order is the cels' alone, so it stands dead while they are not
/// listed: the layers keep the timeline's.
List<PanelFlyoutEntry> layersPanelSettingsEntries(
  LayersPanelView now,
  ValueChanged<LayersPanelView> onChanged,
) {
  final strings = AppText.strings;
  return [
    (false, true).asFlyoutSwitch(
      keyValue: 'layers-view',
      now: now.allCels,
      faceOf: (all) => all
          ? (label: strings.layersViewAll, icon: Icons.table_rows_outlined)
          : (label: strings.layersViewNow, icon: Icons.crop_7_5),
      onSwitched: (all) => onChanged(now.copyWith(allCels: all)),
    ),
    (false, true).asFlyoutSwitch(
      keyValue: 'layers-order',
      now: now.topDown,
      faceOf: (down) => down
          ? (label: strings.layersOrderDown, icon: Icons.arrow_downward)
          : (label: strings.layersOrderUp, icon: Icons.arrow_upward),
      onSwitched: (down) => onChanged(now.copyWith(topDown: down)),
      enabled: now.allCels,
    ),
    const PanelFlyoutDivider(),
    ...LayersPanelPictures.values.asFlyoutChoices(
      current: now.pictures,
      keyPrefix: 'layers-pictures-',
      labelOf: (size) => switch (size) {
        LayersPanelPictures.none => strings.layersPicturesNone,
        LayersPanelPictures.medium => strings.layersPicturesMedium,
        LayersPanelPictures.large => strings.layersPicturesLarge,
      },
      iconOf: (size) => switch (size) {
        LayersPanelPictures.none => Icons.view_headline,
        LayersPanelPictures.medium => Icons.view_list_outlined,
        LayersPanelPictures.large => Icons.photo_size_select_large,
      },
      onPicked: (size) => onChanged(now.copyWith(pictures: size)),
    ),
  ];
}
