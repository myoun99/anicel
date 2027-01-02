import 'package:flutter_test/flutter_test.dart';
import '../helpers/library_source.dart';

/// 🔄**The viewer and the sub viewer each wear their own drawing** — the
/// sheet of icons 유저 approved on 2026-12-31 (icons-say-what-they-open-Q5,
/// 「아이콘들 문제없어 넣자」) shows the two side by side, each under its name.
///
/// ↩️F-46 (유저 2026-08-28) had them wear one: 「둘이 똑같은 아이콘 사용. 다
/// 감안하고 말하는것임」. Held here so that neither is put back for the
/// other's reason.
///
/// ⛔It reads the source: a tab's descriptor is a private switch of the
/// workspace's library, and one icon is no reason to open a seam to it. Where
/// the shape of a case changes it finds nothing, and is red for that.
void main() {
  // The tab table is the State's file plus the collaborator parts it
  // declares (the audit's SRP cuts, 2026-09-02): the scan follows the library.
  final source = librarySource('lib/src/ui/editor_workspace.dart');

  String iconOfCase(String caseLabel) {
    final start = source.indexOf('case EditorWorkspace.$caseLabel:');
    expect(start, isNot(-1), reason: '⛔no case of $caseLabel');
    final next = source.indexOf('      case ', start + 10);
    final block = source.substring(start, next == -1 ? source.length : next);
    final icon = RegExp(r'icon:\s*const Icon\((\w+\.\w+)\)').firstMatch(block);
    expect(icon, isNotNull, reason: '⛔no icon in the case of $caseLabel');
    return icon!.group(1)!;
  }

  test('the viewer wears the viewer, the sub viewer the sub viewer', () {
    expect(iconOfCase('mediaViewerTabId'), 'DrawnIcons.panelViewer');
    expect(iconOfCase('mediaViewerSubTabId'), 'DrawnIcons.panelViewerSub');
  });
}
