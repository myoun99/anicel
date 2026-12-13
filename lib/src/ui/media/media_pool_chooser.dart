import 'package:flutter/material.dart';

import '../../models/media_asset.dart';
import '../text/app_strings.dart';
import '../widgets/app_window.dart';
import 'media_pool_picks.dart';
import 'media_pool_view.dart';

/// What answers which file of the pool a press chooses, where it takes
/// one [takes] takes — null for none chosen.
typedef MediaFileChooser =
    Future<String?> Function(
      BuildContext context,
      bool Function(String path) takes,
    );

/// The pool's own view ([MediaPoolPanel]), as the window shows it: its
/// picks and where it stands are the window's, and a double click on a file
/// it takes answers it ([MediaPoolPanel.onChoose]).
typedef MediaPoolChooserView =
    Widget Function(
      MediaPoolPicks picks,
      ValueNotifier<MediaPoolView> view,
      void Function(MediaAsset asset) onChoose,
    );

/// [window] up — the file it chose, or null.
Future<String?> showMediaPoolChooser(
  BuildContext context,
  MediaPoolChooser window,
) => showDialog<String>(context: context, builder: (_) => window);

/// 🗣️I-222-Q1 (유저 2026-12-13): 「풀 보기를 담은 작은 창」 — the pool's view
/// in a window of its own (its folders, its list or its icons, as the pool
/// stands), whose files the pool's press picks. Those [takes] refuses are
/// dim; 「바꾸기」 answers the one file picked, and so does a double click
/// on it. It needs no pool panel open.
class MediaPoolChooser extends StatefulWidget {
  const MediaPoolChooser({
    super.key,
    required this.title,
    required this.standing,
    required this.takes,
    required this.pool,
  });

  final String title;

  /// Where the pool stands and how it shows its files as the window opens.
  final MediaPoolView standing;

  final bool Function(String path) takes;
  final MediaPoolChooserView pool;

  /// The pool's room in the window — 「작은 창」.
  static const Size poolSize = Size(420, 320);

  @override
  State<MediaPoolChooser> createState() => _MediaPoolChooserState();
}

class _MediaPoolChooserState extends State<MediaPoolChooser> {
  /// The window's own picks — the pool panel's stay as they are.
  final MediaPoolPicks _picks = MediaPoolPicks(claim: () {});

  late final ValueNotifier<MediaPoolView> _view = ValueNotifier(
    widget.standing,
  );

  @override
  void dispose() {
    _picks.dispose();
    _view.dispose();
    super.dispose();
  }

  /// The one file picked, where it is taken — what 「바꾸기」 answers.
  String? get _chosen => switch (_picks.items.value) {
    [MediaPoolFileItem(:final path)] when widget.takes(path) => path,
    _ => null,
  };

  /// A double click's file — one the pool's view took
  /// ([MediaPoolPanel.onChoose] answers no other).
  void _choose(MediaAsset asset) => Navigator.of(context).pop(asset.path);

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    // The window's presses are the pool's own: a press on 「바꾸기」 lets
    // nothing picked go ([MediaPoolPanel] clears its picks on a press
    // outside their group).
    return TapRegion(
      groupId: _picks,
      child: ValueListenableBuilder<List<MediaPoolItem>>(
        valueListenable: _picks.items,
        builder: (context, _, pool) {
          final chosen = _chosen;
          return AppWindow(
            windowKey: const ValueKey<String>('media-pool-chooser'),
            title: widget.title,
            titleIcon: Icons.swap_horiz,
            onClose: () => Navigator.of(context).pop(),
            scrollBody: false,
            body: SizedBox.fromSize(
              size: MediaPoolChooser.poolSize,
              child: pool,
            ),
            actions: [
              AppWindowAction(
                actionKey: const ValueKey<String>('media-pool-chooser-cancel'),
                label: strings.commonCancel,
                onPressed: () => Navigator.of(context).pop(),
              ),
              AppWindowAction(
                actionKey: const ValueKey<String>('media-pool-chooser-choose'),
                label: strings.commonReplace,
                emphasis: AppWindowActionEmphasis.primary,
                onPressed: chosen == null
                    ? null
                    : () => Navigator.of(context).pop(chosen),
              ),
            ],
          );
        },
        child: widget.pool(_picks, _view, _choose),
      ),
    );
  }
}
