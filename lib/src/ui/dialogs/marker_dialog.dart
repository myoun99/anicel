import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/app_frame_count_settings.dart';
import '../../models/project_frame_rate.dart';
import '../../models/ruler_marker.dart' show RulerMarkerColor;
import '../text/app_strings.dart';
import '../text/typed_text.dart';
import '../theme/ruler_marker_palette.dart';
import '../widgets/app_window.dart';
import '../widgets/frame_count_field.dart';
import '../widgets/pill_strip.dart';
import 'instance_edit_dialog.dart';

/// What a marker says, a ruler's and a block's alike: its words on one line
/// and its colour among the six.
///
/// 🗣️I-186 (유저 2026-12-01): 「마커 색은 룰러 마커랑 법 통일. 관련된거
/// 최대한 통일」.
typedef MarkerNote = ({String text, RulerMarkerColor color});

/// What the marker window resolved to: the note as the window left it — and
/// the frames it runs, on a marker that runs some — or its removal.
class MarkerDialogResult {
  const MarkerDialogResult.kept(MarkerNote this.note, {this.length});
  const MarkerDialogResult.deleted() : note = null, length = null;

  /// Null takes the marker off.
  final MarkerNote? note;

  /// The frames it runs — null on a marker that runs none of its own (a
  /// block's).
  final int? length;
}

/// A MARKER'S WINDOW, in the block windows' family
/// ([InstanceEditDialogShell]): its words on one line — Enter is the
/// window's primary button, as in an SE block's (F-584) — its colour, and,
/// where it runs frames of its own (a ruler marker's, I-169), how many.
///
/// 🗣️I-202 (유저 2026-12-08): 「블록의 마커를 더블클릭하면 블록 이름편집말고
/// 마커 편집창 열리게. 마커 이름이랑 색만 있도록 … 이는 룰러마커에도 동일 …
/// 통일」 — ONE window for a ruler's marker and a block's: the block's opens
/// on [length] null, which leaves the count out. ↩️A block marker was
/// edited in its block's own window, under the block's fields (I-186, 유저
/// 2026-12-01: 「이름편집에 추가로 마커편집 항목 등장」).
///
/// 🗣️I-169-Q4 (유저 2026-11-13): 「구간 정하는건 마커 편집창에서만
/// 하도록하고. 이유는 프레임블록처럼 버튼같은거 만들면 편할거같긴한데 오히려
/// 룰러만 작동시키려할때 불편할거같음」 — a ruler marker's length is given HERE
/// and by nothing on the ruler.
///
/// Keys: `<keyPrefix>-text-field`, `<keyPrefix>-color-<name>` and
/// `<keyPrefix>-length`.
class MarkerDialog extends StatefulWidget {
  const MarkerDialog({
    super.key,
    required this.keyPrefix,
    required this.note,
    this.length,
    this.editing = false,
    this.frameRate = ProjectFrameRate.fps24,
    this.onCountEntryChanged,
  });

  final String keyPrefix;

  /// The note the window opens on: the marker's that was opened, or a new
  /// one's.
  final MarkerNote note;

  /// The frames the marker runs — null where it runs none of its own, and
  /// the window asks none.
  final int? length;

  /// Whether the marker stands already — the title's wording, and Delete.
  final bool editing;

  /// The project's rate — what the length is typed against as
  /// seconds+frames ([FrameCountField]).
  final ProjectFrameRate frameRate;

  /// The way a count was just switched to be typed — what every count
  /// window opens on next (I-24-open-entry-Q1).
  final ValueChanged<FrameCountEntry>? onCountEntryChanged;

  @override
  State<MarkerDialog> createState() => _MarkerDialogState();
}

class _MarkerDialogState extends State<MarkerDialog> {
  late final TextEditingController _textController = TextEditingController(
    text: widget.note.text,
  );

  /// The colour and the length given in this sitting, applied on OK.
  late RulerMarkerColor _color = widget.note.color;
  late int? _length = widget.length;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  // The text as typed: a space is a glyph's place on the ribbon, as on an
  // SE block (F-484).
  void _submit() => Navigator.of(context).pop(
    MarkerDialogResult.kept((
      text: _textController.text,
      color: _color,
    ), length: _length),
  );

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    final length = _length;
    final prefix = widget.keyPrefix;
    return InstanceEditDialogShell(
      title: widget.editing
          ? strings.rulerMarkerEditTitle
          : strings.rulerMarkerNewTitle,
      titleIcon: Icons.bookmark_outline,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppWindowField(
            label: strings.rulerMarkerTextLabel,
            emphasized: true,
            child: TextField(
              key: ValueKey<String>('$prefix-text-field'),
              controller: _textController,
              autofocus: true,
              onSubmitted: (_) => _submit(),
              inputFormatters: typedText(),
            ),
          ),
          const SizedBox(height: 12),
          // 🗣️I-169-Q4 (유저 2026-11-13): 「여러 색」 — one of six, always: a
          // grouped choice wears the pills (유저 2026-09-09), each with its
          // ribbon's colour before its name.
          AppWindowField(
            label: strings.rulerMarkerColorLabel,
            child: PillStrip(
              items: [
                for (final each in RulerMarkerColor.values)
                  PillItem(
                    keyValue: '$prefix-color-${each.name}',
                    label: markerColorName(strings, each),
                    selected: _color == each,
                    onTap: () => setState(() => _color = each),
                    leading: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: rulerMarkerRibbon(each),
                      ),
                      child: const SizedBox.square(dimension: _swatchSize),
                    ),
                  ),
              ],
            ),
          ),
          if (length != null) ...[
            const SizedBox(height: 12),
            // A count of frames, typed in the app's one count field (I-24:
            // 「여러곳에서 쓰일테니 공용화」) — a frame at least, which is the
            // marker that stands on one.
            FrameCountField(
              keyPrefix: '$prefix-length',
              label: strings.rulerMarkerLengthLabel,
              framesPerSecond: widget.frameRate.countingBase,
              initialEntry: AppFrameCountSettings.settings.value.lastEntry,
              count: length,
              onEntryChanged: widget.onCountEntryChanged,
              onChanged: (count) =>
                  setState(() => _length = math.max(1, count)),
            ),
          ],
        ],
      ),
      onSubmit: _submit,
      onDelete: widget.editing
          ? () => Navigator.of(context).pop(const MarkerDialogResult.deleted())
          : null,
    );
  }
}

/// The dot a colour's pill wears — the label flyout's (14).
const double _swatchSize = 14;

/// What [color] is called wherever a marker's colour is picked — the
/// window's pills and the marker button's caret.
String markerColorName(AppStrings strings, RulerMarkerColor color) =>
    switch (color) {
      RulerMarkerColor.yellow => strings.rulerMarkerColorYellow,
      RulerMarkerColor.orange => strings.rulerMarkerColorOrange,
      RulerMarkerColor.pink => strings.rulerMarkerColorPink,
      RulerMarkerColor.sky => strings.rulerMarkerColorSky,
      RulerMarkerColor.violet => strings.rulerMarkerColorViolet,
      RulerMarkerColor.white => strings.rulerMarkerColorWhite,
    };
