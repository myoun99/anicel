import 'package:gpu_engine/gpu_engine.dart' show GpuShown;

import '../../models/brush_frame_key.dart';
import '../../models/cut.dart';
import '../../models/import/import_warning.dart';
import '../../models/layer.dart' show LayerStackQueries;
import '../../services/brush_frame_store.dart' show CelUnreadableNow;
import '../../services/persistence/anicel_file_service.dart' show CelLeftOut;
import '../dialogs/unread_cel_window.dart';
import '../text/app_strings.dart';
import 'export_cel_group_plan.dart' show firstExposureOf;

/// The pictures one export — or one save — met that would not read, and
/// what the person said of them: [leftOut], which its files go without and
/// its end notice names. One per run — the next asks again.
///
/// 🗣️an-export-goes-out-without-a-cel-it-could-not-read-a-moment-Q2 (유저
/// 12-16 「추천대로」 = b): 「뺀 채로 내보내기」 pressed once leaves every
/// picture that does not read out of the rest of that export without
/// asking — a working copy the app set aside goes with every picture it
/// held, and asking of each stopped the export as many times.
class UnreadCelsOfARun {
  UnreadCelsOfARun({this.ways = waysToExportPastAnUnreadCel});

  /// What the window of a picture this run met offers.
  final WaysPastAnUnreadCel ways;

  /// The pictures this export's files go without.
  final Set<BrushFrameKey> leftOut = {};

  /// Why each picture [past] met would not read, by the cel — what the
  /// end notice says of those [leftOut].
  final Map<BrushFrameKey, CelUnreadableNow> _missed = {};

  /// Whether the person said to leave out what does not read (-Q2).
  bool _leavesOut = false;

  /// The pictures [leftOut], each with why it would not read.
  Iterable<CelUnreadableNow> get leftOutWhy => [
    for (final cel in leftOut) ?_missed[cel],
  ];

  /// What the end says of the pictures [leftOut], each as a door says one
  /// it could not read, named as [unread] names it — a movie that did not
  /// open once, whatever the frames of it the run went without.
  Set<ImportWarning> leftOutSaid(UnreadPictures unread) => {
    for (final miss in leftOutWhy)
      ImportWarning.celUnreadable(
        unread.nameOf(miss.cel),
        unreadCelWhyWords([miss]),
      ),
  };

  /// [cel] would not read as a frame was made: [ask] puts the window up
  /// with its two ways — unless this export already leaves such pictures
  /// out, when [cel] joins [leftOut] unasked. Answers whether the frame is
  /// made again: false only where the window went with neither pressed
  /// (its export torn down), and the export stops.
  Future<bool> met(
    BrushFrameKey cel, {
    required Future<void> Function(List<UnreadCelWay> ways) ask,
    required Future<bool> Function() readAgain,
  }) async {
    if (_leavesOut) {
      leftOut.add(cel);
      return true;
    }
    var read = false;
    await ask(
      ways(
        readAgain: () async => read = await readAgain(),
        leaveOut: () {
          leftOut.add(cel);
          _leavesOut = true;
        },
      ),
    );
    return read || leftOut.contains(cel);
  }

  /// 🚨[render] — a frame or a file of this export — made again past each
  /// picture that would not read, as the person answers of it ([met]): read
  /// again, or left out of it and of the rest of the run, by the renderers
  /// this run handed [leftOut] (`ExportFrameRenderer.leaveOut`). Every run
  /// of the export window draws through here.
  ///
  /// It stops with the picture's why where the window went with neither
  /// pressed — or its cancel, where it has one —, and where a picture
  /// already [leftOut] would not read again —
  /// a renderer that was not handed [leftOut] draws it on, and the run
  /// would ask of it for ever.
  Future<T> past<T>(
    Future<T> Function() render, {
    required Future<void> Function(
      CelUnreadableNow miss,
      List<UnreadCelWay> ways,
    )
    ask,
    required Future<bool> Function(BrushFrameKey cel) readAgain,
  }) async {
    while (true) {
      try {
        return await render();
      } on CelUnreadableNow catch (miss) {
        if (leftOut.contains(miss.cel)) {
          rethrow;
        }
        _missed[miss.cel] = miss;
        final again = await met(
          miss.cel,
          ask: (ways) => ask(miss, ways),
          readAgain: () => readAgain(miss.cel),
        );
        if (!again) {
          rethrow;
        }
      }
    }
  }

  /// [save] made past the pictures that would not read, as [past] makes a
  /// frame — but what a save goes without it finds itself, all of them in
  /// one run (`AnicelFileService.save`'s `onLeftOut`): handed no ear it
  /// stops at the first, and once the person said to leave them out it is
  /// handed one and says each. [leftOut] is what its last run went without —
  /// one that read by then is in the file.
  Future<T> savePast<T>(
    Future<T> Function(CelLeftOut? onLeftOut) save, {
    required Future<void> Function(
      CelUnreadableNow miss,
      List<UnreadCelWay> ways,
    )
    ask,
    required Future<bool> Function(BrushFrameKey cel) readAgain,
  }) => past(
    () {
      leftOut.clear();
      return save(
        _leavesOut
            ? (miss) {
                _missed[miss.cel] = miss;
                leftOut.add(miss.cel);
              }
            : null,
      );
    },
    ask: ask,
    readAgain: readAgain,
  );
}

/// A run's way past what stops a render, handed to what draws one of its
/// files with a renderer of its own (`writeFrameImage`): the cels that
/// renderer leaves out ([UnreadCelsOfARun.leftOut]), and its render made
/// again past them ([UnreadCelsOfARun.past]) and past a refusal of the
/// graphics device — null where the file goes unwritten for one
/// (`RefusedFramesOfARun.past`).
typedef PastWhatStopsARun = ({
  Set<BrushFrameKey> leaveOut,
  Future<GpuShown?> Function(Future<GpuShown?> Function() render) past,
});

/// [cel] of [cut] as the window of a picture that would not read names it
/// — the edit's and the export's alike: its row, and the frame it first
/// shows on ([firstExposureOf] — a cel has no time of its own, as an
/// export's is sampled there). Null where its row is gone.
String? unreadCelNamed(Cut? cut, BrushFrameKey cel) {
  final layer = cut?.layers.byId(cel.layerId);
  if (layer == null) {
    return null;
  }
  return switch (firstExposureOf(layer, cel.frameId)) {
    final frame? => AppText.strings.imIntoRowCell(layer.name, frame + 1),
    null => layer.name,
  };
}

/// The one name every window of a picture that would not read gives [cel]
/// of [cut] — the export's and a take's alike: a sheet's handwriting
/// ([ofASheet]) by its cut, 「<컷> 용지 손글씨」 as the memory window says it
/// (브러시/렌더링, 12-17); a cel by its row and frame ([unreadCelNamed]),
/// its row's id where the row is gone.
String unreadPictureNamed(
  BrushFrameKey cel, {
  required Cut? cut,
  required bool ofASheet,
}) {
  if (ofASheet) {
    final ink = AppText.strings.memoryItemSheetInk;
    return cut == null ? ink : '${cut.name} $ink';
  }
  return unreadCelNamed(cut, cel) ?? cel.layerId.value;
}
