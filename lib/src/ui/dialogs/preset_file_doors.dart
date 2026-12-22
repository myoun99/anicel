import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../../models/kept_preset.dart';
import '../../services/kept_preset_library.dart';
import '../../services/persistence/file_type_groups.dart';
import '../../services/persistence/folder_grant.dart';
import '../../services/persistence/settings_file.dart';
import '../../services/preset_file.dart';
import '../menu/opened_files_door.dart' show OpenedFilesDoor;
import '../text/app_strings.dart';
import 'app_confirm_dialog.dart' show showAppNotice;
import 'folder_pick_flow.dart';
import 'settings_file_export.dart';

/// Where one kind of preset is kept, as a preset file reaches it: the
/// [document] its store names it by in a file, and [take], which adds what
/// a file holds of it — what it added, a line for each, none where this
/// build cannot read it.
///
/// 🗣️one-file-type-for-every-preset (유저 2026-12-20): the file says its
/// kinds by what it holds, never by its name — so each kind is one of these
/// beside its store, and a file that holds several goes to each.
typedef PresetShelf = ({
  String document,
  Future<List<String>> Function(SettingsFile file) take,
});

/// The shelf of [document]: what [read] finds of it in a file, put away by
/// [keep] — which answers the line to say of each, in their order.
PresetShelf presetShelf<T>(
  String document, {
  required List<T>? Function(SettingsFile file) read,
  required FutureOr<List<String>> Function(List<T> brought) keep,
}) => (
  document: document,
  take: (file) async => switch (read(file)) {
    final brought? when brought.isNotEmpty => await keep(brought),
    _ => const [],
  },
);

/// The presets of [kept], as a preset file reaches them — each said as
/// [brought] words it. One of an id this device keeps comes in in its place
/// ([KeptPresetLibrary.keep]), as a company paper's does.
PresetShelf keptPresetShelf<P extends KeptPreset<P>>(
  KeptPresetLibrary<P> kept, {
  required String Function(String name) brought,
}) => presetShelf(
  kept.document,
  read: kept.presetsOf,
  keep: (presets) async {
    for (final preset in presets) {
      await kept.keep(preset);
    }
    return [for (final preset in presets) brought(preset.name)];
  },
);

/// The preset file [name], holding [bytes], added to [shelves] by what it
/// holds — what to say of it: a line for each preset it added, and one
/// where the file holds what this build reads as no preset.
///
/// ONE way in for a preset file, wherever it comes from — 「파일 열기」, a
/// drop, the fx presets' 「불러오기…」, the company papers' — and whatever
/// kind it holds: a palette opened in the fx presets' window goes to the
/// palettes, and the line says so. ↩️The palettes', the papers' and the fx
/// presets' each had one of their own till 2026-12-20.
Future<String> bringPresetFile(
  List<PresetShelf> shelves,
  String name,
  Uint8List bytes,
) async {
  final file = readPresetFile(bytes);
  if (file == null) {
    return AppText.strings.imUnreadable(name);
  }
  final said = <String>[];
  var unread = file.documents.isEmpty;
  for (final document in file.documents.keys) {
    final shelf = shelves
        .where((shelf) => shelf.document == document)
        .firstOrNull;
    final added = await shelf?.take(file) ?? const [];
    said.addAll(added);
    unread = unread || added.isEmpty;
  }
  return [
    ...said,
    if (unread) AppText.strings.presetsUnread(name),
  ].join('\n');
}

/// [picked] preset files brought in from a window that keeps presets
/// ([bringPresetFile]) — what each said shown over it.
Future<void> bringPickedPresetFiles(
  BuildContext context,
  List<PresetShelf> shelves,
  Iterable<FolderGrant> picked,
) async {
  final said = [
    for (final grant in picked)
      await OpenedFilesDoor.bringGranted(
        grant,
        (name, bytes) => bringPresetFile(shelves, name, bytes),
      ),
  ].nonNulls.toList();
  if (said.isNotEmpty && context.mounted) {
    await showAppNotice(
      context,
      title: AppText.strings.commonNotice,
      message: said.join('\n'),
      windowKey: const ValueKey<String>('preset-import-notice'),
    );
  }
}

/// 「読み込み…」: the preset files the person picks, each brought onto
/// [shelves] ([bringPickedPresetFiles]).
Future<void> pickPresetFiles(
  BuildContext context,
  List<PresetShelf> shelves,
) async {
  final picked = await pickFileGrantsForUser(
    context,
    supportedExtensions: presetFileExtensions,
    allowMultiple: true,
    acceptsDocuments: true,
  );
  if (context.mounted) {
    await bringPickedPresetFiles(context, shelves, picked);
  }
}

/// The preset [name], of the kind the person knows as [kind], put in their
/// hands as the file it leaves this device in (`.anipreset`) holding what
/// [contents] makes — the kind in the file's name, which its extension no
/// longer says.
Future<void> handPresetFileToUser(
  BuildContext context, {
  required String name,
  required String kind,
  required FutureOr<String> Function() contents,
}) => handSettingsFileToUser(
  context,
  name: '$name ($kind)',
  type: FileTypeGroups.anicelPreset,
  contents: contents,
);

/// The shelves the app keeps presets on, handed down to what opens a window
/// that brings preset files in.
class PresetShelvesScope extends InheritedWidget {
  const PresetShelvesScope({
    super.key,
    required this.shelves,
    required super.child,
  });

  /// Asked where a file comes in: a shelf holds what its store holds then.
  final List<PresetShelf> Function() shelves;

  /// The shelves over [context] — for a press, which has nothing to
  /// rebuild. A window's own context stands under the app's navigator, not
  /// under this: it is opened with them.
  static List<PresetShelf> of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PresetShelvesScope>()!.shelves();

  @override
  bool updateShouldNotify(PresetShelvesScope oldWidget) => false;
}
