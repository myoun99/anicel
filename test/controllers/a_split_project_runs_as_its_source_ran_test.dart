import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart'
    show newProjectToSplitInto, newUntitledProject;
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/timesheet_info.dart';

/// 🗣️I-227-Q3 = a (유저 2026-12-16: 「원래 설정 그대로」): a project cuts are
/// split out into runs as the one they were split from ran — EVERY setting
/// it takes of it, each read on its own. ↩️The session's pin read three of
/// them (its rate, its camera, its sheet's title); 검증/메인PC took the
/// other eleven away and it stayed green (12-16, card I-227).
void main() {
  test('every setting a split project takes of its source is the source\'s '
      '— each set apart from a new project\'s own first', () {
    final fresh = newUntitledProject();
    final source = fresh.copyWith(
      frameRate: const ProjectFrameRate.integer(30),
      cameraSize: const CanvasSize(width: 1234, height: 567),
      background: const ProjectBackground.color(0xFF123456),
      backdropArgb: 0xFF654321,
      backdropNone: !fresh.backdropNone,
      pasteboardArgb: 0xFF0A0B0C,
      pasteboardNone: !fresh.pasteboardNone,
      pasteboardSize: PasteboardSize.values.firstWhere(
        (size) => size != fresh.pasteboardSize,
      ),
      pasteboardInUse: !fresh.pasteboardInUse,
      seLinesRead: !fresh.seLinesRead,
      timesheetInfo: const TimesheetInfo(title: 'Sheet', episode: '7'),
      cameraInstructions: CameraInstructionSet(
        defs: fresh.cameraInstructions.defs.sublist(1),
      ),
      audioSampleRate: 22050,
      audioSpeedNumerator: 1000,
      audioSpeedDenominator: 1001,
    );
    final settings = <String, Object? Function(Project project)>{
      'frameRate': (project) => project.frameRate,
      'cameraSize': (project) => project.cameraSize,
      'background': (project) => project.background,
      'backdropArgb': (project) => project.backdropArgb,
      'backdropNone': (project) => project.backdropNone,
      'pasteboardArgb': (project) => project.pasteboardArgb,
      'pasteboardNone': (project) => project.pasteboardNone,
      'pasteboardSize': (project) => project.pasteboardSize,
      'pasteboardInUse': (project) => project.pasteboardInUse,
      'seLinesRead': (project) => project.seLinesRead,
      'timesheetInfo': (project) => project.timesheetInfo,
      'cameraInstructions': (project) => project.cameraInstructions,
      'audioSampleRate': (project) => project.audioSampleRate,
      'audioSpeedNumerator': (project) => project.audioSpeedNumerator,
      'audioSpeedDenominator': (project) => project.audioSpeedDenominator,
    };
    for (final MapEntry(key: setting, value: read) in settings.entries) {
      expect(
        read(source),
        isNot(read(fresh)),
        reason: '⛔premise: the source\'s $setting is not a new project\'s',
      );
    }

    final split = newProjectToSplitInto(source);

    for (final MapEntry(key: setting, value: read) in settings.entries) {
      expect(read(split), read(source), reason: setting);
    }
  });
}
