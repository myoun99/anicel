// The engine's Rust library puts the window up (rust/native/file_window),
// and its name is found in that code asset.
@DefaultAsset(gpuEngineAsset)
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:io' show Platform;

import 'package:ffi/ffi.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../core/on_a_worker.dart';
import 'gpu_engine_asset.dart';
import 'windows_boxes.dart';

final class _Ask extends Struct {
  @Int32()
  external int kind;
  @Int32()
  external int many;
  external Pointer<Utf16> folder;
  external Pointer<Utf16> name;
  external Pointer<Utf16> button;
  external Pointer<Utf16> filters;
  @Int32()
  external int filterCount;
}

final class _Answer extends Struct {
  @Int32()
  external int status;
  @Int32()
  external int filter;
  external Pointer<Utf16> paths;
  @Int32()
  external int length;
}

@Native<Pointer<Void> Function(Pointer<_Ask>)>(symbol: 'qa_file_window_open')
external Pointer<Void> _open(Pointer<_Ask> ask);

// ⛔Never a leaf: it waits for a person, and a leaf call holds every isolate
// of the group at the collector's next turn.
@Native<Pointer<_Answer> Function(Pointer<Void>)>(
  symbol: 'qa_file_window_answer',
)
external Pointer<_Answer> _answer(Pointer<Void> window);

@Native<Void Function(Pointer<_Answer>)>(symbol: 'qa_file_window_forget')
external void _forget(Pointer<_Answer> answer);

@Native<Void Function(Pointer<Void>)>(symbol: 'qa_file_window_let_go')
external void _letGo(Pointer<Void> window);

/// What was picked: the paths — none where it was cancelled — and which of
/// the filters stood, counted from one (0 none).
typedef _Picked = ({List<String> paths, int filter});

/// What a file window is there to pick (`FileWindowAsk.kind`).
enum _Kind { file, folder, place }

/// WINDOWS' FILE WINDOW, ON A THREAD OF ITS OWN: the pickers of
/// `file_selector`, answered here and not by its Windows plugin, which puts
/// the window up on the thread the app draws on.
///
/// Card the-app-stands-while-windows-builds-its-file-window (관제
/// 2026-12-26): the app stood till the system had built the window — 6 s in
/// the user's — and for as long as the place it opens at did not answer.
///
/// The window belongs to the app's, held from the moment one is asked for:
/// nothing of the app is pressed or typed in while it is on its way or up,
/// and everything else of it goes on.
final class WindowsFileWindow extends FileSelectorPlatform {
  /// The file windows on their way or up, each till it is answered and the
  /// app is let go of.
  static final Set<Future<void>> _standing = {};

  /// Every file window put down as its own 취소 puts it down — done once each
  /// has been answered and the app is pressed and typed into again.
  ///
  /// 🚨WHAT AN APP ASKED TO CLOSE DOES FIRST (12-27, 검증/서피스: WM_CLOSE
  /// while a file window stood froze the app, and it had to be killed): the
  /// VM an exit shuts down waits for its every worker, and the one here
  /// waits for a person — whose window no longer has an app under it. And
  /// the app's own question before it goes, 「저장할까요」, is asked in a
  /// window that is held till then.
  ///
  /// ⚠️One still being built has no window to put down yet: it is put down
  /// as it comes up.
  static Future<void> putDown() async {
    while (_standing.isNotEmpty) {
      cancelBoxesOfOtherThreads();
      await Future.any([
        Future.wait(_standing),
        Future<void>.delayed(const Duration(milliseconds: 20)),
      ]);
    }
  }

  /// Answers every file window from here on, on Windows.
  static void install() {
    if (Platform.isWindows) {
      FileSelectorPlatform.instance = WindowsFileWindow();
    }
  }

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => (await _files(
    false,
    acceptedTypeGroups,
    initialDirectory,
    confirmButtonText,
  )).firstOrNull;

  @override
  Future<List<XFile>> openFiles({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) => _files(true, acceptedTypeGroups, initialDirectory, confirmButtonText);

  static Future<List<XFile>> _files(
    bool many,
    List<XTypeGroup>? groups,
    String? folder,
    String? button,
  ) async {
    final options = FileDialogOptions(
      initialDirectory: folder,
      confirmButtonText: button,
    );
    final picked = await _pick(
      _Kind.file,
      options,
      many: many,
      groups: groups,
    );
    return [for (final path in picked.paths) XFile(path)];
  }

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async {
    final picked = await _pick(
      _Kind.place,
      options,
      groups: acceptedTypeGroups,
    );
    return picked.paths.isEmpty
        ? null
        : FileSaveLocation(
            picked.paths.first,
            activeFilter: picked.filter == 0
                ? null
                : acceptedTypeGroups?[picked.filter - 1],
          );
  }

  @override
  Future<String?> getDirectoryPathWithOptions(
    FileDialogOptions options,
  ) async => (await _pick(_Kind.folder, options)).paths.firstOrNull;

  @override
  Future<List<String>> getDirectoryPathsWithOptions(
    FileDialogOptions options,
  ) async => (await _pick(_Kind.folder, options, many: true)).paths;

  static Future<_Picked> _pick(
    _Kind kind,
    FileDialogOptions options, {
    bool many = false,
    List<XTypeGroup>? groups,
  }) => standing(() => _asked(kind, options, many: many, groups: groups));

  /// [window], from its being asked for to its being let go of, as one
  /// [putDown] puts down.
  @visibleForTesting
  static Future<T> standing<T>(Future<T> Function() window) async {
    final gone = Completer<void>();
    _standing.add(gone.future);
    try {
      return await window();
    } finally {
      _standing.remove(gone.future);
      gone.complete();
    }
  }

  static Future<_Picked> _asked(
    _Kind kind,
    FileDialogOptions options, {
    required bool many,
    required List<XTypeGroup>? groups,
  }) async {
    final filters = filterWords(groups ?? const []);
    final window = using((arena) {
      Pointer<Utf16> word(String? said) =>
          said == null ? nullptr : said.toNativeUtf16(allocator: arena);
      final ask = arena<_Ask>()
        ..ref.kind = kind.index
        ..ref.many = many ? 1 : 0
        ..ref.folder = word(options.initialDirectory)
        ..ref.name = word(
          options is SaveDialogOptions ? options.suggestedName : null,
        )
        ..ref.button = word(options.confirmButtonText)
        ..ref.filters = word(filters.join('\x00'))
        ..ref.filterCount = filters.length ~/ 2;
      return _open(ask).address;
    });
    try {
      // A worker waits: the window stands for as long as a person takes.
      return await onAWorker(() => _waitedFor(window));
    } finally {
      // Here, on the thread that opened it: the app is its to let go.
      _letGo(Pointer.fromAddress(window));
    }
  }

  static _Picked _waitedFor(int window) {
    final answer = _answer(Pointer.fromAddress(window));
    try {
      final told = answer.ref;
      if (told.status != 0 && told.status != 1) {
        throw StateError(
          'the file window was refused: '
          '0x${told.status.toUnsigned(32).toRadixString(16)}',
        );
      }
      final paths = told.paths.toDartString(length: told.length);
      return (
        paths: paths.isEmpty ? const [] : paths.split('\x00'),
        filter: told.filter,
      );
    } finally {
      _forget(answer);
    }
  }

  /// [groups] as the window is told them: what each is called and its
  /// patterns, one after the other. A group of no extensions shows every
  /// file, and may only where it says so — one meant for another platform's
  /// kinds would show them all, unasked.
  @visibleForTesting
  static List<String> filterWords(List<XTypeGroup> groups) => [
    for (final group in groups) ...[
      group.label ?? '',
      switch (group.extensions ?? const <String>[]) {
        [] when group.allowsAny => '*.*',
        [] => throw ArgumentError.value(
          group,
          'group',
          'names no extension, and Windows knows files by nothing else',
        ),
        final extensions => [for (final one in extensions) '*.$one'].join(';'),
      },
    ],
  ];
}
