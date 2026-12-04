import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';

import '../../core/path_names.dart';
import 'folder_grant.dart';
import 'move_into_folder.dart';
import 'session_scratch.dart';

/// Where a photo comes from: the device's photo library, or its camera.
enum PhotoSource { library, camera }

/// Why no photo came, where the device said: the camera is turned off for
/// this app, there is no camera, or the window would not open.
enum PhotoRefusal { cameraOff, noCamera, unavailable }

/// What a photo window answered: the photos it handed over — none when the
/// person backed out — or why it handed none.
typedef PhotoPick = ({List<FolderGrant> photos, PhotoRefusal? refused});

/// 🗣️I-189 (유저 2026-12-03: 「폰같은거에 프로툴 보면 갤러리에서 고르기 …
/// 추가로 카메라 버튼 … 최대한 통합코드」; -Q3 2026-12-04: 「image_picker
/// (Flutter 팀 공식)」): a phone's or a tablet's photo library and camera,
/// each photo handed over as the one door takes any file
/// ([handedPath]).
///
/// A photo the window hands over is a copy the plugin made in the app's
/// cache — not a file the person keeps anywhere, so nothing may point at
/// it past this run. It is MOVED into this run's room as an opened copy
/// ([SessionScratch.freshOpenedCopy]) — a Drive document's law: carried
/// into a project, let go once read.
///
/// 🗣️-Q5 (유저 2026-12-04: 「그대로 — 임포트해야 남는다」): a photo the
/// camera takes is kept by importing it alone. Cancelled in the import
/// window, its copy is let go and it is nowhere — the app does not save it
/// to the device's photo library, which would ask leave to write there and
/// a package more.
///
/// Android's photo picker and iOS's PHPicker ask no permission
/// (`requestFullMetadata: false`); the camera is the system's camera app.
abstract final class PhotoPicker {
  /// Whether [operatingSystem] has a photo library and a camera to open —
  /// the two mobiles. A desktop's photos are files (I-189-Q2, 유저
  /// 2026-12-04: 「흐리게(누를 수 없음)」), and image_picker gives a desktop
  /// no camera — Q4 「지금은 흐리게 — 모바일 먼저」.
  static bool opensOn(String operatingSystem) =>
      operatingSystem == 'android' || operatingSystem == 'ios';

  /// [opensOn] the machine the app runs on.
  static bool get opensHere => opensOn(FolderPicker.operatingSystem);

  /// Test seam for the window: the paths of the photos it handed over, as
  /// the plugin answers them, or a [PlatformException] as it throws one.
  ///
  /// ⚠️Reset in `test/flutter_test_config.dart`, like the picker seams.
  @visibleForTesting
  static Future<List<String>> Function(PhotoSource source)? debugWindow;

  /// Test seam for what Android hands back of a window it closed the app
  /// behind ([lostPhotos]).
  @visibleForTesting
  static Future<List<String>> Function()? debugLost;

  /// Opens [source]'s window and answers what it handed over.
  static Future<PhotoPick> pick(PhotoSource source) async {
    final List<String> handed;
    try {
      handed = await (debugWindow ?? _window)(source);
    } on PlatformException catch (error) {
      return (photos: const <FolderGrant>[], refused: refusalOf(error.code));
    }
    return (photos: _broughtIn(handed), refused: null);
  }

  /// The photos a window handed over while Android closed the app behind
  /// it — memory runs short on a tablet with the camera open, and the app
  /// starts again with nothing to answer the window to. Asked once a run,
  /// at its start; none on any other OS.
  static Future<List<FolderGrant>> lostPhotos() async {
    if (FolderPicker.operatingSystem != 'android') {
      return const [];
    }
    try {
      return _broughtIn(await (debugLost ?? _lost)());
    } on Object {
      // Nothing to hand back is what a window that lost nothing says.
      return const [];
    }
  }

  /// Why the window answered [code] — the plugin's error codes on both
  /// mobiles.
  @visibleForTesting
  static PhotoRefusal refusalOf(String code) => switch (code) {
    'camera_access_denied' => PhotoRefusal.cameraOff,
    'no_available_camera' => PhotoRefusal.noCamera,
    _ => PhotoRefusal.unavailable,
  };

  static Future<List<String>> _window(PhotoSource source) async {
    final picker = ImagePicker();
    switch (source) {
      case PhotoSource.library:
        return [
          for (final photo in await picker.pickMultiImage(
            requestFullMetadata: false,
          ))
            photo.path,
        ];
      case PhotoSource.camera:
        final photo = await picker.pickImage(
          source: ImageSource.camera,
          requestFullMetadata: false,
        );
        return [?photo?.path];
    }
  }

  static Future<List<String>> _lost() async {
    final response = await ImagePicker().retrieveLostData();
    return [for (final photo in response.files ?? const <XFile>[]) photo.path];
  }

  /// [handed], each moved into an opened copy of its own under its own
  /// name, as the door takes a file.
  static List<FolderGrant> _broughtIn(List<String> handed) => [
    for (final path in handed) handedPath(_movedIn(path)),
  ];

  static String _movedIn(String path) {
    final copy = SessionScratch.freshOpenedCopy(fileNameOfPath(path));
    moveFileOnto(path, copy);
    return copy;
  }
}
