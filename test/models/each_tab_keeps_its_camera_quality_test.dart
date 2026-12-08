import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/export_preset.dart';
import 'package:anicel/src/models/export_spec.dart';

/// EACH TAB THAT SHOOTS THROUGH THE CAMERA KEEPS ITS OWN 「카메라 품질」 —
/// 🗣️F-652-Q3 (유저 2026-12-05): 「따로로 하자. 둘다 기본값은
/// 프로방식으로」: the Sequence, Image, Cels and Conte tabs each say how
/// the camera's picture lands in what they write, kept as the tab's last
/// value and its presets' are, 최고 where nothing says otherwise — not the
/// screen's row (`AppCameraLookSettings`).
void main() {
  /// Each tab's spec landing as [look], and its spec read back from JSON.
  final tabs = <String, (ExportTabSpec Function(PictureLanding look),
      ExportTabSpec Function(Map<String, dynamic> json))>{
    'sequence': (
      (look) => SequenceExportSpec(cameraLook: look),
      SequenceExportSpec.fromJson,
    ),
    'image': (
      (look) => ImageExportSpec(cameraLook: look),
      ImageExportSpec.fromJson,
    ),
    'cels': (
      (look) => CelsExportSpec(cameraLook: look),
      CelsExportSpec.fromJson,
    ),
    'conte': (
      (look) => ConteExportSpec(cameraLook: look),
      ConteExportSpec.fromJson,
    ),
  };

  PictureLanding lookOf(ExportTabSpec spec) => switch (spec) {
    SequenceExportSpec(:final cameraLook) => cameraLook,
    ImageExportSpec(:final cameraLook) => cameraLook,
    CelsExportSpec(:final cameraLook) => cameraLook,
    ConteExportSpec(:final cameraLook) => cameraLook,
    _ => throw StateError('$spec shoots through no camera'),
  };

  test('a tab nobody touched lands 최고, and says nothing of it', () {
    expect(cameraLookUnsaid, PictureLanding.smooth);
    for (final unsaid in [
      const SequenceExportSpec(),
      const ImageExportSpec(),
      const CelsExportSpec(),
      const ConteExportSpec(),
    ]) {
      expect(lookOf(unsaid), PictureLanding.smooth, reason: '$unsaid');
      expect(unsaid.toJson(), isNot(contains('cameraLook')), reason: '$unsaid');
    }
  });

  test('every choice of every tab round-trips through its JSON, and a word '
      'no build wrote reads as 최고', () {
    for (final MapEntry(key: tab, value: (make, read)) in tabs.entries) {
      for (final look in PictureLanding.values) {
        final spec = make(look);
        expect(lookOf(read(spec.toJson())), look, reason: '$tab $look');
      }
      expect(
        make(PictureLanding.fitted).toJson()['cameraLook'],
        'fitted',
        reason: tab,
      );
      final unread = {...make(PictureLanding.fitted).toJson(), 'cameraLook': 1};
      expect(lookOf(read(unread)), PictureLanding.smooth, reason: tab);
    }
  });

  test('the choice is part of each tab\'s spec, so a preset and the last '
      'value notice it', () {
    for (final MapEntry(key: tab, value: (make, _)) in tabs.entries) {
      final best = make(PictureLanding.smooth);
      final draft = make(PictureLanding.fitted);
      expect(draft, isNot(best), reason: tab);
      expect(draft.hashCode, isNot(best.hashCode), reason: tab);
    }
  });

  test('a preset carries it, and so does the tab\'s last value', () {
    for (final MapEntry(key: tab, value: (make, _)) in tabs.entries) {
      final draft = make(PictureLanding.fitted);
      final preset = ExportPreset(
        id: ExportPresetId('preset-$tab'),
        name: tab,
        spec: draft,
      );
      expect(
        lookOf(ExportPreset.fromJson(preset.toJson())!.spec),
        PictureLanding.fitted,
        reason: tab,
      );
      final last = const ExportTabSpecs().withSpec(draft);
      expect(
        lookOf(ExportTabSpecs.fromJson(last.toJson()).specFor(draft.tab)),
        PictureLanding.fitted,
        reason: tab,
      );
    }
  });
}
