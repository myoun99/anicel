import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release
/// -Q3): 「신 파일이어도 열 수는 있고 못 불러온 항목만 빨간색/경고 아이콘」.
/// A guide of a family this build has no word for — one a newer Anicel has
/// — stays in its cut's list, acts on no stroke and draws nothing (its
/// handles, `a_guide_of_a_family_unread_warns_in_the_library_test`), and goes
/// back into a file as the file wrote it. ↩️The whole file
/// was refused.
void main() {
  Map<String, dynamic> fisheye() => {
    'id': {'value': 'g-fish'},
    'name': 'Fish-eye 1',
    'shape': {
      'kind': 'fisheye',
      'centre': {'x': 10, 'y': 20},
      'future': [1, 'two'],
    },
    'visible': true,
  };

  final symmetry = DrawingGuide(
    id: const GuideId('g-sym'),
    name: 'Symmetry 1',
    shape: SymmetryShape(
      axis: GuideAxis(origin: CanvasPoint(x: 100, y: 100), angleDegrees: 90),
    ),
  );

  test('🎯it reads as the unread family, its name its own', () {
    final guide = DrawingGuide.fromJson(fisheye());

    expect(guide.kind, GuideKind.unread);
    expect(guide.shape, isA<UnreadGuideShape>());
    expect(guide.name, 'Fish-eye 1');
  });

  test('🎯it goes back into a file as the file wrote it — and what every '
      'guide holds as this build was told', () {
    expect(DrawingGuide.fromJson(fisheye()).toJson(), fisheye());
    final renamed = DrawingGuide.fromJson(
      fisheye(),
    ).copyWith(name: 'Lens', visible: false);
    expect(renamed.toJson(), {...fisheye(), 'name': 'Lens', 'visible': false});
    expect(DrawingGuide.fromJson(renamed.toJson()), renamed);
  });

  test('🎯it acts on no stroke — the acting symmetry pointed at it is '
      'none, and it snaps no stroke', () {
    final guides = CutGuides.fromJson({
      'guides': [fisheye(), symmetry.toJson()],
      'activeSymmetry': {'value': 'g-fish'},
    });

    expect(guides.activeSymmetryId, isNull);
    expect(guides.actingSymmetry, isNull);
    expect(guides.snappingPerspectives, isEmpty);
    expect([for (final guide in guides.unreadGuides) guide.name], [
      'Fish-eye 1',
    ]);
    expect(guides.symmetryGuides.single, symmetry);
  });
}
