import 'package:flutter/foundation.dart' show setEquals;

import '../../models/media_asset.dart' show KeptFrom, MediaCarry;
import '../../models/project_font_file.dart';
import '../persistence/media_staging_store.dart';
import 'media_byte_source.dart';
import 'project_font_sources.dart';
import 'project_media_sources.dart';

/// What a save asks about everything it carries beside its cels, before it
/// knows where any of it is: names, and the places a name may be found in —
/// plain data, so a worker can go and look ([carriesFound]).
///
/// 🚨★★★**THE SAVE ASKED THE DISK ON THE THREAD THAT DRAWS** (card
/// a-save-asks-the-drive-on-the-screens-thread-as-it-begins, 2026-12-25):
/// the bound file's directory, the head of each sound, whether each
/// conform is there — a few ms, until the drive is a cloud's. 🔬Its app
/// held every read of the user's file for 3–5 s about 12 s after a save
/// (2026-12-24), and a save begun just then stood the screen for 1.2 s and
/// 2.8 s reading the directory.
typedef CarriesAsked = ({
  /// The project file the session is bound to, and what its record says it
  /// holds (`ProjectFile.mediaInFile`, `ProjectFile.fontsInFile`).
  ({String? path, Set<String> media, Set<String> fonts}) file,

  /// The carries the project names, and the file each was taken from.
  Map<MediaCarry, KeptFrom> media,

  /// The carries a reader holds right now, whatever the project names.
  ///
  /// ⛔A HELD carry does not leave, even when the project no longer carries
  /// it: something reads it by offset right now — a viewer on an asset just
  /// taken out of the pool, a canvas row an undo may bring back — and
  /// leaving would make its span a hole the push-down writes over. It leaves
  /// with the first save after the reader lets go (audit 2026-09-24,
  /// `carried-bytes-audit-0924`).
  /// 🆕STORED, not merely kept (audit 09-25, `audit-0925-carry-follow`): it
  /// used to be a name the in-place save declined to drop, so a whole write
  /// — a save-as, a torn tail healed — left it behind, and the record of
  /// what the file holds (`mediaInFile`) never listed it: a reader holding
  /// it was told its bytes had moved to the ORIGINAL and followed there, and
  /// an undo that brought the asset back read the original too.
  Set<MediaCarry> held,

  /// The fonts registered with the project, and where this device's library
  /// keeps each one it has.
  List<ProjectFontFile> fonts,
  Map<String, String> deviceFonts,

  /// This run's room as it stands ([MediaStagingStore.asItStands]) — null
  /// where nothing is named that it could keep: asked for, it is built.
  MediaStagingStore? staging,

  /// Where this machine would keep the conform of each carry's path, at the
  /// project's audio settings.
  Map<String, String?> conforms,
  ({int sampleRate, int speedNumerator, int speedDenominator}) audio,
});

/// Where everything a save asked about is right now ([carriesFound]).
typedef CarriesFound = ({
  Map<MediaCarry, MediaByteSource> media,
  ProjectConforms conforms,
  ProjectFontsToStore fonts,

  /// What the bound file holds and the save does not carry forward.
  List<MediaLeftBehind> leftBehind,
});

/// Whether [now] asks for what [before] asked for, so that what was found
/// for the one answers the other: the names, and the settings a conform is
/// named after. Where they may be found does not move while a save runs.
bool asksForTheSame(CarriesAsked before, CarriesAsked now) =>
    before.audio == now.audio &&
    setEquals({...before.media.keys}, {...now.media.keys}) &&
    setEquals(
      {for (final font in before.fonts) font.carriedAs},
      {for (final font in now.fonts) font.carriedAs},
    );

/// Where each of what [asked] names is, the bound file's directory read ONCE
/// for all of them. The disk is waited for: a worker's to run.
CarriesFound carriesFound(CarriesAsked asked) {
  late final file = projectFileAsRead(asked.file.path);
  final media = {
    for (final MapEntry(:key, :value) in heldCarriesFound(
      asked.held,
      mediaInFile: asked.file.media,
      projectFile: () => file,
      staging: asked.staging,
    ).entries)
      if (value.at != MediaBytesAt.original) key: value.stored,
    // The project's answer for a carry it names wins, being the same bytes
    // resolved the save's own way.
    ...projectMediaSources(
      carries: asked.media,
      projectFile: () => file,
      mediaInFile: asked.file.media,
      staging: asked.staging,
    ),
  };
  final fonts = projectFontSources(
    fonts: asked.fonts,
    projectFile: () => file,
    staging: asked.staging,
    deviceFontFile: (name) => asked.deviceFonts[name],
  );
  return (
    media: media,
    conforms: projectConformSources(
      carries: {...asked.media.keys},
      conformBasePathFor: (path) => asked.conforms[path],
      sounds: media,
      projectFile: () => file,
      sampleRate: asked.audio.sampleRate,
      speedNumerator: asked.audio.speedNumerator,
      speedDenominator: asked.audio.speedDenominator,
    ),
    fonts: fonts,
    leftBehind: [
      ...mediaLeftBehind(
        projectFilePath: asked.file.path,
        mediaInFile: asked.file.media,
        mediaToStore: media,
      ),
      ...fontsLeftBehind(
        projectFilePath: asked.file.path,
        fontsInFile: asked.file.fonts,
        held: fonts.held,
      ),
    ],
  );
}

/// Where the bytes of each of [held] are now, for the readers that hold them
/// ([storedMediaBytesFor]).
///
/// The project file's directory is read only when the file holds one of them:
/// a carry not saved yet has nothing in there to find.
Map<MediaCarry, ({MediaByteSource stored, MediaBytesAt at})> heldCarriesFound(
  Set<MediaCarry> held, {
  required Set<String> mediaInFile,
  required ProjectFileAsRead? Function() projectFile,
  required MediaStagingStore? staging,
}) => {
  for (final carry in held)
    carry: switch (mediaEntryHeld(mediaInFile, carry) ? projectFile() : null) {
      final file => storedMediaBytesFor(
        carry,
        layout: file?.layout,
        archivePath: file?.path,
        staging: staging,
      ),
    },
};
