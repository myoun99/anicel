import 'dart:io' show OSError, PathExistsException;

import 'package:file_selector/file_selector.dart' show XTypeGroup;
import 'package:flutter/material.dart';

import '../../core/on_a_worker.dart';
import '../../core/path_names.dart';
import '../../models/media_asset.dart';
import '../../services/audio/conform_wav_export.dart';
import '../../services/media/media_byte_source.dart';
import '../../services/media/medium_file.dart';
import '../../services/persistence/file_type_groups.dart';
import '../../services/persistence/same_file.dart';
import '../../services/project_lookup.dart' show mediaKindCanCarrySound;
import '../dialogs/app_confirm_dialog.dart' show fileErrorWords, showAppNotice;
import '../dialogs/app_progress_dialog.dart' show AppWaitWindow;
import '../dialogs/dialog_verb.dart' show showDialogVerb, submitActions;
import '../dialogs/folder_pick_flow.dart'
    show askToReplace, handWrittenFileToUser, handWrittenFilesToUser;
import '../export/export_plan.dart'
    show claimedOutputName, sanitizeExportFileComponent;
import '../text/app_strings.dart';
import '../widgets/app_window.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/panel_flyout.dart';

/// What a pool file is written out as.
///
/// 🗣️유저 2026-12-29: 「미디어풀에 있는 파일 내보내기기능도 있으면
/// 좋겠는데 … 지금있는 wav로내보내기를 없애고 내보내기 형식에서 wav고르게하면
/// 기능적으로 확장되니까 좋고. 목적은 사실 미디어풀에있는 파일 그대로
/// 내보내기만 하면되긴해」.
enum PoolFileFormat {
  /// The file itself, byte for byte.
  original,

  /// Its sound, as a 16-bit WAV ([writeConformAsWav]).
  wav;

  String get label => switch (this) {
    original => AppText.strings.mediaExportOriginal,
    wav => 'WAV',
  };

  /// Whether a file of [kind] can be written as this. ⛔A format some of the
  /// files cannot be written as is not offered for them together: none is
  /// left out unsaid.
  bool takes(MediaAssetKind kind) => switch (this) {
    original => true,
    wav => mediaKindCanCarrySound(kind),
  };

  /// What [asset] is called written as this: as the pool shows it — the
  /// same name in either format — with the file's own extension, or this
  /// one's.
  String nameOf(MediaAsset asset) {
    final file = fileNameOfPath(asset.path);
    final dot = file.lastIndexOf('.');
    return '${sanitizeExportFileComponent(asset.name)}${switch (this) {
      original => dot <= 0 ? '' : file.substring(dot),
      wav => '.wav',
    }}';
  }

  List<XTypeGroup> get _typeGroups => switch (this) {
    original => const [],
    wav => const [FileTypeGroups.wav],
  };
}

/// Where the bytes of a pool file, and of the sound in it, are read from.
typedef PoolFileReads = ({
  HoldMediaBytes hold,
  Future<MediaByteSource?> Function(String path) conformNow,
});

/// The pool's 「내보내기」: [files] written out, in the format its window is
/// answered with, where the user says.
Future<void> exportPoolFiles(
  BuildContext context,
  List<MediaAsset> files, {
  required PoolFileReads reads,
}) async {
  final format = await showDialogVerb<PoolFileFormat>(
    context,
    (_) => PoolExportWindow(files: files),
  );
  if (format != null && context.mounted) {
    await handPoolFilesToUser(context, files, format, reads: reads);
  }
}

/// [files] as [format], handed to the user: one is asked a save window,
/// several a folder.
///
/// A file that cannot come out — it is not there, it has no sound — is not
/// asked a place, and every one that did not come out is said at the end,
/// each with why.
Future<void> handPoolFilesToUser(
  BuildContext context,
  List<MediaAsset> files,
  PoolFileFormat format, {
  required PoolFileReads reads,
}) => _HandOver(context, files, format, reads).run();

/// One [handPoolFilesToUser], and what of it did not come out.
class _HandOver {
  _HandOver(this.context, this.files, this.format, this.reads);

  final BuildContext context;
  final List<MediaAsset> files;
  final PoolFileFormat format;
  final PoolFileReads reads;

  final List<({MediaAsset file, String why})> _left = [];

  Future<void> run() async {
    final ready = await _behind(_able);
    if (ready.isNotEmpty && context.mounted) {
      await (ready.length == 1 ? _askAFile(ready.single) : _askAFolder(ready));
    }
    if (_left.isNotEmpty && context.mounted) {
      await showAppNotice(
        context,
        title: AppText.strings.commonNotice,
        message: files.length == 1
            ? _left.single.why
            : [
                for (final one in _left) '${one.file.name}: ${one.why}',
              ].join('\n'),
      );
    }
  }

  /// The files that can come out.
  Future<List<MediaAsset>> _able(void Function(double done) report) async {
    final able = <MediaAsset>[];
    for (final (index, file) in files.indexed) {
      if (await _wentThrough(file, _whyNot(file))) {
        able.add(file);
      }
      report((index + 1) / files.length);
    }
    return able;
  }

  Future<void> _askAFile(MediaAsset file) => handWrittenFileToUser(
    context,
    suggestedName: format.nameOf(file),
    acceptedTypeGroups: format._typeGroups,
    // Its window asked about what stands there.
    write: (path) => _behind(
      (report) => _wentThrough(file, _write(file, path, report, over: true)),
    ),
  );

  Future<void> _askAFolder(List<MediaAsset> ready) => handWrittenFilesToUser(
    context,
    write: (folder) async {
      final (:names, :taken) = await _behind(
        (_) async => onAWorker(
          _placing(folder, [
            for (final file in ready)
              (name: format.nameOf(file), original: await _readFrom(file)),
          ]),
        ),
      );
      if (taken.isNotEmpty &&
          !(context.mounted && await askToReplace(context, taken))) {
        return;
      }
      await _behind((report) async {
        for (final (index, file) in ready.indexed) {
          await _wentThrough(
            file,
            _write(
              file,
              pathInFolder(folder, names[index]),
              (done) => report((index + done) / ready.length),
              over: taken.contains(names[index]),
            ),
          );
        }
      });
    },
  );

  /// [task] behind the wait window — bare where the screen it would stand
  /// on went while a place was picked.
  Future<T> _behind<T>(
    Future<T> Function(void Function(double done) report) task,
  ) => context.mounted
      ? AppWaitWindow.working(
          AppText.strings.exExport,
        ).standBehind<T>(context, task)
      : task((_) {});

  /// Whether [step] of [file] went through: what it answers is why not, and
  /// what it threw is, in the words a person reads.
  Future<bool> _wentThrough(MediaAsset file, Future<String?> step) async {
    String? why;
    try {
      why = await step;
    } on Object catch (error) {
      why = fileErrorWords(error);
    }
    if (why != null) {
      _left.add((file: file, why: why));
    }
    return why == null;
  }

  /// Why [file] cannot be written, before a place is asked for it — null
  /// where it can.
  Future<String?> _whyNot(MediaAsset file) async {
    final there = await readOnHeldBytes(
      reads.hold,
      file.path,
      (source) => onAWorker(source.existsSync),
    );
    return !there
        ? AppText.strings.imNotFound(file.path)
        : format == PoolFileFormat.wav &&
              await reads.conformNow(file.path) == null
        ? AppText.strings.mediaExportWavNoAudio
        : null;
  }

  /// The file [file]'s bytes are — null where they are the project's own.
  ///
  /// ⛔Held for the question alone, and one file after another: a hold waits
  /// out a save, and a save waits for what is held.
  Future<String?> _readFrom(MediaAsset file) => readOnHeldBytes(
    reads.hold,
    file.path,
    (source) async => source.wholeFilePath,
  );

  /// [file] written at [path] — null, or why it did not come out. Another
  /// file standing there is replaced where the user was asked [over] it.
  ///
  /// 🚨Never over the file itself, in either format ([StandsThere.itself]):
  /// its WAV over a WAV would be the user's original written anew at 16 bits.
  Future<String?> _write(
    MediaAsset file,
    String path,
    void Function(double done) report, {
    required bool over,
  }) async {
    switch (await onAWorker(_standing(path, await _readFrom(file)))) {
      case StandsThere.itself:
        return null;
      case StandsThere.another when !over:
        throw PathExistsException(path, const OSError(), 'it came meanwhile');
      case StandsThere.another || StandsThere.nothing:
        break;
    }
    switch (format) {
      case PoolFileFormat.original:
        await readOnHeldBytes(
          reads.hold,
          file.path,
          (source) => writeMediumAsItIs(source, path, onProgress: report),
        );
        return null;
      case PoolFileFormat.wav:
        return await writeConformAsWav(
              conformNow: () => reads.conformNow(file.path),
              destinationPath: path,
            )
            ? null
            : AppText.strings.mediaExportWavUnread;
    }
  }
}

StandsThere Function() _standing(String path, String? original) =>
    () => standsAt(path, original: original);

({List<String> names, List<String> taken}) Function() _placing(
  String folder,
  List<PoolFileOut> files,
) => () {
  final names = poolFileNamesIn(folder, files);
  return (names: names, taken: namesTakenIn(folder, files, names));
};

/// One file on its way into a folder: what it would be called there, and
/// the file its bytes are read from — null where they are the project's own.
typedef PoolFileOut = ({String name, String? original});

/// What each of [files] is called in [folder]: its own name, or the exports'
/// one bump of it ([claimedOutputName]) where another of them has it.
///
/// 🚨**NONE IS WRITTEN OVER ANOTHER'S ORIGINAL.** They are written one after
/// another, and one of them may lie in the very folder picked: a file of its
/// name written first would be what is read when its own turn comes. The
/// name of a file lying there is its own, whichever is written first. What
/// else stands in the folder is asked about first ([namesTakenIn]).
List<String> poolFileNamesIn(String folder, List<PoolFileOut> files) {
  final taken = <String>{};
  String keyOf(String name) => name.toLowerCase();
  bool over(String name, PoolFileOut file) =>
      standsAt(pathInFolder(folder, name), original: file.original) ==
      StandsThere.itself;
  String named(PoolFileOut file) {
    while (true) {
      final name = claimedOutputName(file.name, taken, keyOf: keyOf);
      if (!files.any((other) => over(name, other))) {
        return name;
      }
    }
  }

  return [
    for (final file in files)
      if (over(file.name, file)) file.name else named(file),
  ];
}

/// Those of [names], each of [files] written in [folder] under, another file
/// has there: what is written over ([askToReplace]). One lying there under
/// its own name is not — it is left as it is.
///
/// ↩️They were written over unasked, as an export writes over its files
/// (I-161-Q10 「덮어쓴다」) — but an export makes its files again, and what
/// stands where a pool's file goes may be an original of the user's.
List<String> namesTakenIn(
  String folder,
  List<PoolFileOut> files,
  List<String> names,
) => [
  for (final (index, name) in names.indexed)
    if (standsAt(
          pathInFolder(folder, name),
          original: files[index].original,
        ) ==
        StandsThere.another)
      name,
];

/// The export's one question: which format. Pops it on 내보내기, nothing on
/// Cancel.
///
/// 🗣️I-117 (유저 2026-10-21): 「형식 고르는건 기본적으로 출력창에서 코덱
/// 고르듯이 리스트팝오버로」.
class PoolExportWindow extends StatefulWidget {
  const PoolExportWindow({super.key, required this.files});

  final List<MediaAsset> files;

  @override
  State<PoolExportWindow> createState() => _PoolExportWindowState();
}

class _PoolExportWindowState extends State<PoolExportWindow> {
  PoolFileFormat _format = PoolFileFormat.original;

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    final files = widget.files;
    return AppWindow(
      windowKey: const ValueKey<String>('media-export-dialog'),
      title: strings.exExport,
      titleIcon: Icons.upload_file_outlined,
      onClose: () => Navigator.of(context).pop(),
      width: 300,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          AppWindowField(
            label: strings.exFileLabel,
            child: EllipsisText(
              files.length == 1
                  ? PoolFileFormat.original.nameOf(files.single)
                  : strings.exFileCount(files.length),
              key: const ValueKey<String>('media-export-files'),
              maxLines: 1,
            ),
          ),
          AppWindowField(
            label: strings.exFormat,
            child: PanelFlyoutButton(
              key: const ValueKey<String>('media-export-format'),
              label: _format.label,
              expand: true,
              entriesBuilder: () => PoolFileFormat.values.asFlyoutValueChoices(
                current: _format,
                choiceOf: (format) => PanelFlyoutChoice(
                  key: 'media-export-format-${format.name}',
                  label: format.label,
                  enabled: files.every((file) => format.takes(file.kind)),
                ),
                onPicked: (format) => setState(() => _format = format),
              ),
            ),
          ),
        ],
      ),
      actions: submitActions(
        context,
        label: strings.exExport,
        keys: (
          cancel: const ValueKey<String>('media-export-cancel-button'),
          submit: const ValueKey<String>('media-export-button'),
        ),
        onSubmit: () => Navigator.of(context).pop(_format),
      ),
    );
  }
}
