import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer_sections.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/tab_rail_wiring.dart';

/// 🗣️F-689 (유저 2026-12-10): 「각 버튼 위에 섹션 고정 버튼 넣음 … 그냥
/// 표시off일때도 고정누르면 표시on되면서 고정도 on되는식」 — and F-689-Q1
/// 「고정은 기억된다」 (「다시 표시켜면 고정된상태로 켜짐」): the pin's press
/// pins and shows, and hiding a section leaves its pin where it was.
void main() {
  late EditorSessionManager session;

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
  });
  tearDown(() => session.dispose());

  Set<TimelineSection> pinned() => session.railView.pinnedSections.value;
  Set<TimelineSection> hidden() => session.railView.hiddenSections.value;
  TabRailWiring rail() => TabRailWiring.of(session);

  test('a shown section is pinned and let go by its pin, each section '
      'alone', () {
    rail().togglePin(TimelineSection.se);
    expect(pinned(), {TimelineSection.se});
    rail().togglePin(TimelineSection.camera);
    expect(pinned(), {TimelineSection.se, TimelineSection.camera});
    rail().togglePin(TimelineSection.se);
    expect(pinned(), {TimelineSection.camera});
    expect(hidden(), isEmpty, reason: 'a pin shows nothing it need not');
  });

  test('the pin of a hidden section shows it, pinned', () {
    rail().toggleSection(TimelineSection.camera);
    expect(hidden(), {TimelineSection.camera});
    rail().togglePin(TimelineSection.camera);
    expect(hidden(), isEmpty);
    expect(pinned(), {TimelineSection.camera});
  });

  test('hiding a pinned section keeps its pin: shown again, it is pinned — '
      'and its pin shows it and keeps it pinned', () {
    rail().togglePin(TimelineSection.se);
    rail().toggleSection(TimelineSection.se);
    expect(hidden(), {TimelineSection.se});
    expect(pinned(), {TimelineSection.se}, reason: 'remembered');
    rail().toggleSection(TimelineSection.se);
    expect(hidden(), isEmpty);
    expect(pinned(), {TimelineSection.se});

    rail().toggleSection(TimelineSection.se);
    rail().togglePin(TimelineSection.se);
    expect(hidden(), isEmpty);
    expect(pinned(), {TimelineSection.se});
  });
}
